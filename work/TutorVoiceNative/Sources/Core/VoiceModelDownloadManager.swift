import AppKit
import Combine
import Foundation

// MARK: - Downloadable Local Breeze Voice Model Manager

enum VoiceModelDownloadSource: String, CaseIterable, Identifiable {
    case hfMirror = "hf_mirror"
    case huggingface = "huggingface"
    case githubRelease = "github_release"
    case serverHosted = "server_hosted"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hfMirror: return "HF-Mirror 国内镜像"
        case .huggingface: return "HuggingFace 官方"
        case .githubRelease: return "GitHub / Gitee 镜像"
        case .serverHosted: return "我的服务器托管"
        }
    }
}

struct VoiceModelFileSpec: Equatable, Decodable {
    let path: String
    let size: Int64
}

private struct ServerModelManifestResponse: Decodable {
    let repo: String?
    let revision: String?
    let totalBytes: Int64?
    let files: [VoiceModelFileSpec]

    enum CodingKeys: String, CodingKey {
        case repo, revision, files
        case totalBytes = "total_bytes"
    }
}

@MainActor
final class VoiceModelDownloadManager: NSObject, ObservableObject {
    static let shared = VoiceModelDownloadManager()

    /// Complete file manifest for `mlx-community/Breeze-TTS-2-mlx-8bit` @ `c6e4a2ff6ab9afba68b7853de802273ffe23fb49`.
    static let defaultFiles: [VoiceModelFileSpec] = [
        VoiceModelFileSpec(path: "config.json", size: 12_379),
        VoiceModelFileSpec(path: "generation_config.json", size: 251),
        VoiceModelFileSpec(path: "model.safetensors.index.json", size: 98_863),
        VoiceModelFileSpec(path: "special_tokens_map.json", size: 886),
        VoiceModelFileSpec(path: "tokenizer.json", size: 33_386_945),
        VoiceModelFileSpec(path: "tokenizer_config.json", size: 1_157_960),
        VoiceModelFileSpec(path: "audio_tokenizer/config.json", size: 2_336),
        VoiceModelFileSpec(path: "audio_tokenizer/configuration.json", size: 76),
        VoiceModelFileSpec(path: "audio_tokenizer/preprocessor_config.json", size: 234),
        VoiceModelFileSpec(path: "audio_tokenizer/model.safetensors", size: 682_293_092),
        VoiceModelFileSpec(path: "model.safetensors", size: 3_885_721_536),
        VoiceModelFileSpec(path: "LICENSE", size: 18_856),
        VoiceModelFileSpec(path: "NOTICE", size: 146),
        VoiceModelFileSpec(path: "README.md", size: 863)
    ]

    static var totalExpectedBytes: Int64 {
        defaultFiles.reduce(0) { $0 + $1.size }
    }

    @Published var isDownloading: Bool = false
    @Published var progress: Double = 0
    @Published var downloadedBytes: Int64 = 0
    @Published var totalBytes: Int64 = VoiceModelDownloadManager.totalExpectedBytes
    @Published var currentFileName: String = ""
    @Published var statusMessage: String = ""
    @Published var errorMessage: String = ""
    @Published var installedCacheRoot: URL? = nil
    @Published var installedSizeBytes: Int64 = 0

    private var activeTask: URLSessionDownloadTask? = nil
    private var activeSession: URLSession? = nil
    private var activeDelegate: DownloadDelegate? = nil
    private var isCancelled = false

    private override init() {
        super.init()
        refreshLocalStatus()
    }

    var isInstalled: Bool {
        installedCacheRoot != nil
    }

    var isRemovableAppSupportInstall: Bool {
        guard let installedCacheRoot else { return false }
        return installedCacheRoot.standardizedFileURL.path
            == BreezeServer.appSupportModelCacheRoot.standardizedFileURL.path
    }

    static func effectiveServerBaseURL(
        explicit: String,
        agentTurnEndpoint: String,
        cloudTTSEndpoint: String
    ) -> String {
        let trimmed = explicit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        for candidate in [cloudTTSEndpoint, agentTurnEndpoint] {
            let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: clean),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  let host = url.host else {
                continue
            }
            var comps = URLComponents()
            comps.scheme = scheme
            comps.host = host
            comps.port = url.port
            if let origin = comps.string {
                return origin
            }
        }
        return ""
    }

    static func downloadURL(
        for relativePath: String,
        source: VoiceModelDownloadSource,
        serverBaseURL: String,
        revision: String = BreezeServer.breezeRevision
    ) -> URL? {
        let cleanRel = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanRel.isEmpty else { return nil }
        switch source {
        case .hfMirror:
            return URL(string: "https://hf-mirror.com/\(BreezeServer.breezeRepoID)/resolve/\(revision)/\(cleanRel)")
        case .huggingface:
            return URL(string: "https://huggingface.co/\(BreezeServer.breezeRepoID)/resolve/\(revision)/\(cleanRel)")
        case .githubRelease:
            let base = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let effectiveBase = base.isEmpty
                ? "https://github.com/knnybb/oneByone/releases/latest/download"
                : base
            guard let baseURL = URL(string: effectiveBase),
                  let scheme = baseURL.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  baseURL.host != nil else {
                return nil
            }
            return URL(string: "\(effectiveBase)/\(cleanRel)")
        case .serverHosted:
            let base = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let baseURL = URL(string: base),
                  let scheme = baseURL.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  baseURL.host != nil else {
                return nil
            }
            if base.hasSuffix("/files") {
                return URL(string: "\(base)/\(cleanRel)")
            }
            return URL(string: "\(base)/v1/tts/model/files/\(cleanRel)")
        }
    }

    static func manifestURL(serverBaseURL: String) -> URL? {
        let base = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let baseURL = URL(string: base),
              let scheme = baseURL.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              baseURL.host != nil else {
            return nil
        }
        return URL(string: "\(base)/v1/tts/model/manifest")
    }

    static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = bytes >= 1_000_000_000 ? [.useGB] : (bytes >= 1_000_000 ? [.useMB] : [.useKB])
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }

    func refreshLocalStatus() {
        let resolved = BreezeServer.resolveExistingModelCacheRoot()
        installedCacheRoot = resolved
        if let resolved {
            let repoDir = BreezeServer.hubRepoFolder(in: resolved)
            installedSizeBytes = Self.directoryAllocatedSize(at: repoDir)
            if !isDownloading && errorMessage.isEmpty {
                let isWorkspaceDev = resolved.standardizedFileURL.path != BreezeServer.appSupportModelCacheRoot.standardizedFileURL.path
                statusMessage = isWorkspaceDev
                    ? "已检测到开发库本地权重（\(Self.formatByteCount(installedSizeBytes))）"
                    : "本地语音模型已就绪（\(Self.formatByteCount(installedSizeBytes))）"
            }
        } else {
            installedSizeBytes = 0
            if !isDownloading && errorMessage.isEmpty {
                statusMessage = "未检测到本地语音模型（约 \(Self.formatByteCount(Self.totalExpectedBytes))）"
            }
        }
    }

    func startDownload(
        source: VoiceModelDownloadSource,
        serverBaseURL: String,
        sessionToken: String = "",
        targetCacheRoot: URL? = nil,
        minimumMainWeightsBytes: Int64 = 1_000_000_000
    ) {
        guard !isDownloading else { return }

        if source == .serverHosted && Self.manifestURL(serverBaseURL: serverBaseURL) == nil {
            errorMessage = "请先填写有效的模型服务器地址（https://... 或本机地址）"
            return
        }
        if source == .githubRelease {
            let trimmed = serverBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                guard let checkURL = URL(string: trimmed), isSecureOrLoopback(checkURL) else {
                    errorMessage = "镜像下载基础地址必须使用 HTTPS（或本机调试地址）"
                    return
                }
            }
        }
        if source == .serverHosted,
           let checkURL = Self.manifestURL(serverBaseURL: serverBaseURL),
           !isSecureOrLoopback(checkURL) {
            errorMessage = "远程模型服务器必须使用 HTTPS（仅本机调试可用 HTTP）"
            return
        }

        isCancelled = false
        isDownloading = true
        errorMessage = ""
        progress = 0
        downloadedBytes = 0
        totalBytes = Self.totalExpectedBytes
        currentFileName = "准备下载清单…"
        statusMessage = "正在从「\(source.title)」连接下载…"

        let destinationRoot = targetCacheRoot ?? BreezeServer.appSupportModelCacheRoot
        let cleanToken = sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            do {
                let (revision, specs) = try await resolveManifestIfAvailable(
                    source: source,
                    serverBaseURL: serverBaseURL,
                    sessionToken: cleanToken
                )
                let snapDir = BreezeServer.snapshotDirectory(in: destinationRoot, revision: revision)
                let repoDir = BreezeServer.hubRepoFolder(in: destinationRoot)
                let refsDir = repoDir.appendingPathComponent("refs", isDirectory: true)
                try FileManager.default.createDirectory(at: snapDir, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: refsDir, withIntermediateDirectories: true)

                let totalSize = specs.reduce(Int64(0)) { $0 + $1.size }
                self.totalBytes = max(1, totalSize)

                var completedBytes: Int64 = 0
                for spec in specs {
                    if self.isCancelled { throw CancellationError() }

                    let destFile = snapDir.appendingPathComponent(spec.path)
                    try FileManager.default.createDirectory(at: destFile.deletingLastPathComponent(), withIntermediateDirectories: true)

                    // Resume/skip files already fully downloaded cleanly on disk (follow symlinks for HF hub caches)
                    let resolvedDestPath = destFile.resolvingSymlinksInPath().path
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: resolvedDestPath),
                       let existingSize = (attrs[.size] as? NSNumber)?.int64Value,
                       spec.size > 0,
                       existingSize == spec.size {
                        completedBytes += spec.size
                        self.downloadedBytes = completedBytes
                        self.progress = min(1.0, Double(completedBytes) / Double(max(1, totalSize)))
                        continue
                    }

                    guard let fileURL = Self.downloadURL(
                        for: spec.path,
                        source: source,
                        serverBaseURL: serverBaseURL,
                        revision: revision
                    ) else {
                        throw NSError(
                            domain: "VoiceModelDownload",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: "无法构建模型下载地址：\(spec.path)"]
                        )
                    }

                    self.currentFileName = spec.path
                    self.statusMessage = "正在下载 \(spec.path)…"

                    let baseOffset = completedBytes
                    let expectedFileBytes = spec.size
                    let fileToken = (source == .serverHosted && isSecureOrLoopback(fileURL))
                        ? TutorBackendServer.shared.authToken(for: fileURL, explicitSessionToken: cleanToken)
                        : ""
                    let downloadedTempURL = try await downloadSingleFile(
                        from: fileURL,
                        bearerToken: fileToken
                    ) { writtenBytes, expectedTotal in
                        let effectiveFileProgress = min(writtenBytes, max(expectedFileBytes, expectedTotal))
                        let combined = baseOffset + effectiveFileProgress
                        self.downloadedBytes = combined
                        self.progress = min(0.999, Double(combined) / Double(max(1, totalSize)))
                    }

                    if FileManager.default.fileExists(atPath: destFile.path) {
                        try FileManager.default.removeItem(at: destFile)
                    }
                    try FileManager.default.moveItem(at: downloadedTempURL, to: destFile)

                    let actualSize = (try? FileManager.default.attributesOfItem(atPath: destFile.path)[.size] as? NSNumber)?.int64Value ?? expectedFileBytes
                    completedBytes += actualSize > 0 ? actualSize : expectedFileBytes
                    self.downloadedBytes = completedBytes
                    self.progress = min(1.0, Double(completedBytes) / Double(max(1, totalSize)))
                }

                let refMain = refsDir.appendingPathComponent("main")
                try revision.write(to: refMain, atomically: true, encoding: .utf8)

                guard BreezeServer.isCompleteModelSnapshot(snapDir, minimumMainWeightsBytes: minimumMainWeightsBytes) else {
                    throw NSError(
                        domain: "VoiceModelDownload",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "模型文件校验未通过（核心权重文件缺失或不完整），请重试"]
                    )
                }

                BreezeServer.shared.invalidateReadiness()
                self.isDownloading = false
                self.progress = 1.0
                self.currentFileName = ""
                self.errorMessage = ""
                self.refreshLocalStatus()
                self.statusMessage = "本地语音模型下载完成，可立即开启 Breeze MLX 流式语音"
            } catch is CancellationError {
                self.isDownloading = false
                self.currentFileName = ""
                self.errorMessage = ""
                self.statusMessage = "已取消下载（已完成的切片会保留，下次点击可续传）"
            } catch {
                self.isDownloading = false
                self.currentFileName = ""
                self.errorMessage = "下载失败：\(error.localizedDescription)"
                self.refreshLocalStatus()
            }
        }
    }

    func cancelDownload() {
        isCancelled = true
        activeTask?.cancel()
        activeSession?.invalidateAndCancel()
        activeTask = nil
        activeSession = nil
        activeDelegate = nil
    }

    func deleteAppSupportModelCache() {
        guard !isDownloading else { return }
        BreezeServer.shared.stop()
        let root = BreezeServer.appSupportModelCacheRoot
        if FileManager.default.fileExists(atPath: root.path) {
            try? FileManager.default.removeItem(at: root)
        }
        BreezeServer.shared.invalidateReadiness()
        errorMessage = ""
        refreshLocalStatus()
    }

    func revealInFinder() {
        let target = installedCacheRoot ?? BreezeServer.appSupportModelCacheRoot
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    @discardableResult
    func importLocalModelDirectory(
        from sourceURL: URL,
        targetCacheRoot: URL? = nil,
        minimumMainWeightsBytes: Int64 = 1_000_000_000
    ) -> Bool {
        guard !isDownloading else { return false }
        let fm = FileManager.default
        guard let matchedSnapshot = Self.locateModelSnapshotDirectory(
            under: sourceURL,
            minimumMainWeightsBytes: minimumMainWeightsBytes,
            fileManager: fm
        ) else {
            errorMessage = "所选目录中未找到完整的 Breeze-TTS-2 模型（需包含 config.json、tokenizer.json、audio_tokenizer/model.safetensors 和 model.safetensors）"
            return false
        }

        let destinationRoot = targetCacheRoot ?? BreezeServer.appSupportModelCacheRoot
        let snapDir = BreezeServer.snapshotDirectory(in: destinationRoot, revision: BreezeServer.breezeRevision)
        let repoDir = BreezeServer.hubRepoFolder(in: destinationRoot)
        let refsDir = repoDir.appendingPathComponent("refs", isDirectory: true)

        do {
            if fm.fileExists(atPath: snapDir.path) {
                try fm.removeItem(at: snapDir)
            }
            try fm.createDirectory(at: snapDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createDirectory(at: refsDir, withIntermediateDirectories: true)

            let resolvedSource = matchedSnapshot.resolvingSymlinksInPath()
            try Self.copyDirectoryResolvingSymlinks(from: resolvedSource, to: snapDir, fileManager: fm)
            let refMain = refsDir.appendingPathComponent("main")
            try BreezeServer.breezeRevision.write(to: refMain, atomically: true, encoding: .utf8)

            guard BreezeServer.isCompleteModelSnapshot(snapDir, minimumMainWeightsBytes: minimumMainWeightsBytes, fileManager: fm) else {
                errorMessage = "导入后的模型文件校验未通过，请确认原始模型目录完整"
                return false
            }

            BreezeServer.shared.invalidateReadiness()
            errorMessage = ""
            if targetCacheRoot == nil {
                refreshLocalStatus()
            }
            statusMessage = "已成功导入本地语音模型，可立即开启 Breeze MLX"
            return true
        } catch {
            errorMessage = "导入本地模型失败：\(error.localizedDescription)"
            return false
        }
    }

    private static func locateModelSnapshotDirectory(
        under rootURL: URL,
        minimumMainWeightsBytes: Int64,
        fileManager: FileManager
    ) -> URL? {
        if BreezeServer.isCompleteModelSnapshot(rootURL, minimumMainWeightsBytes: minimumMainWeightsBytes, fileManager: fileManager) {
            return rootURL
        }
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for case let candidate as URL in enumerator {
            let depth = candidate.pathComponents.count - rootURL.pathComponents.count
            if depth > 5 {
                enumerator.skipDescendants()
                continue
            }
            let isDir = (try? candidate.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir && BreezeServer.isCompleteModelSnapshot(candidate, minimumMainWeightsBytes: minimumMainWeightsBytes, fileManager: fileManager) {
                return candidate
            }
        }
        return nil
    }

    private static func copyDirectoryResolvingSymlinks(from src: URL, to dst: URL, fileManager: FileManager) throws {
        try fileManager.createDirectory(at: dst, withIntermediateDirectories: true)
        let items = try fileManager.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)
        for item in items {
            let resolved = item.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDir) else { continue }
            let target = dst.appendingPathComponent(item.lastPathComponent)
            if isDir.boolValue {
                try copyDirectoryResolvingSymlinks(from: resolved, to: target, fileManager: fileManager)
            } else {
                if fileManager.fileExists(atPath: target.path) {
                    try fileManager.removeItem(at: target)
                }
                try fileManager.copyItem(at: resolved, to: target)
            }
        }
    }

    // MARK: - Private Download Plumbing

    private func resolveManifestIfAvailable(
        source: VoiceModelDownloadSource,
        serverBaseURL: String,
        sessionToken: String
    ) async throws -> (revision: String, specs: [VoiceModelFileSpec]) {
        if source == .serverHosted, let manifestURL = Self.manifestURL(serverBaseURL: serverBaseURL) {
            var req = URLRequest(url: manifestURL, timeoutInterval: 10.0)
            let resolvedToken = TutorBackendServer.shared.authToken(for: manifestURL, explicitSessionToken: sessionToken)
            if !resolvedToken.isEmpty && isSecureOrLoopback(manifestURL) {
                req.setValue("Bearer \(resolvedToken)", forHTTPHeaderField: "Authorization")
            }
            if let (data, response) = try? await URLSession.shared.data(for: req),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let parsed = try? JSONDecoder().decode(ServerModelManifestResponse.self, from: data),
               !parsed.files.isEmpty {
                let rev = (parsed.revision ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (rev.isEmpty ? BreezeServer.breezeRevision : rev, parsed.files)
            }
        }
        return (BreezeServer.breezeRevision, Self.defaultFiles)
    }

    private func downloadSingleFile(
        from url: URL,
        bearerToken: String,
        onProgress: @escaping @MainActor (Int64, Int64) -> Void
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = DownloadDelegate(onProgress: { written, total in
                Task { @MainActor in
                    onProgress(written, total)
                }
            }, onFinish: { [weak self] result in
                Task { @MainActor in
                    self?.activeSession?.finishTasksAndInvalidate()
                    self?.activeTask = nil
                    self?.activeSession = nil
                    self?.activeDelegate = nil
                    continuation.resume(with: result)
                }
            })

            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 3600
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            var req = URLRequest(url: url, timeoutInterval: 30)
            if !bearerToken.isEmpty {
                req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
            }
            let task = session.downloadTask(with: req)
            self.activeDelegate = delegate
            self.activeSession = session
            self.activeTask = task
            task.resume()
        }
    }

    private static func directoryAllocatedSize(at url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Int64, Int64) -> Void
    private var onFinish: ((Result<URL, Error>) -> Void)?
    private var copiedTempURL: URL?

    init(
        onProgress: @escaping (Int64, Int64) -> Void,
        onFinish: @escaping (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            let err = NSError(
                domain: "VoiceModelDownload",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) (\(downloadTask.originalRequest?.url?.lastPathComponent ?? ""))"]
            )
            complete(with: .failure(err))
            return
        }
        // Preserve temp file outside URLSession auto-cleanup scope
        let safeTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("breeze_dl_\(UUID().uuidString).part")
        do {
            if FileManager.default.fileExists(atPath: safeTemp.path) {
                try FileManager.default.removeItem(at: safeTemp)
            }
            try FileManager.default.copyItem(at: location, to: safeTemp)
            copiedTempURL = safeTemp
            complete(with: .success(safeTemp))
        } catch {
            complete(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            complete(with: .failure(error))
        } else if let copiedTempURL {
            complete(with: .success(copiedTempURL))
        }
    }

    private func complete(with result: Result<URL, Error>) {
        guard let finish = onFinish else { return }
        onFinish = nil
        finish(result)
    }
}

import Foundation

/// Manages discovery, health probing, and lifecycle of the local Breeze-TTS-2 MLX server.
public final class BreezeServer {
    public static let shared = BreezeServer()

    public static let defaultBaseURL = "http://127.0.0.1:8080"
    public static let breezeRepoID = "mlx-community/Breeze-TTS-2-mlx-8bit"
    public static let breezeRevision = "c6e4a2ff6ab9afba68b7853de802273ffe23fb49"
    private static let maxStartupAttempts = 25
    private static let failureCooldownSeconds: TimeInterval = 15

    public static var appSupportModelCacheRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("同桌老师/VoiceModels/BreezeMLX", isDirectory: true)
    }

    public static func hubRepoFolder(in cacheRoot: URL) -> URL {
        let dirName = "models--" + breezeRepoID.replacingOccurrences(of: "/", with: "--")
        return cacheRoot
            .appendingPathComponent("hub", isDirectory: true)
            .appendingPathComponent(dirName, isDirectory: true)
    }

    public static func snapshotDirectory(in cacheRoot: URL, revision: String = breezeRevision) -> URL {
        hubRepoFolder(in: cacheRoot)
            .appendingPathComponent("snapshots", isDirectory: true)
            .appendingPathComponent(revision, isDirectory: true)
    }

    public static func isCompleteModelSnapshot(
        _ snapshotDir: URL,
        minimumMainWeightsBytes: Int64 = 1_000_000_000,
        fileManager: FileManager = .default
    ) -> Bool {
        let configURL = snapshotDir.appendingPathComponent("config.json")
        let indexURL = snapshotDir.appendingPathComponent("model.safetensors.index.json")
        let tokenizerURL = snapshotDir.appendingPathComponent("tokenizer.json")
        let weightsURL = snapshotDir.appendingPathComponent("model.safetensors")
        let audioTokURL = snapshotDir.appendingPathComponent("audio_tokenizer/model.safetensors")
        guard fileManager.fileExists(atPath: configURL.path),
              fileManager.fileExists(atPath: indexURL.path),
              fileManager.fileExists(atPath: tokenizerURL.path),
              fileManager.fileExists(atPath: audioTokURL.path),
              let attrs = try? fileManager.attributesOfItem(atPath: weightsURL.resolvingSymlinksInPath().path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return size >= minimumMainWeightsBytes
    }

    public static func resolveExistingModelCacheRoot(
        projectRoot: URL? = discoverProjectRoot(),
        appSupportRoot: URL = appSupportModelCacheRoot,
        minimumMainWeightsBytes: Int64 = 1_000_000_000,
        fileManager: FileManager = .default
    ) -> URL? {
        var cacheCandidates: [URL] = [appSupportRoot]
        if let projectRoot {
            cacheCandidates.append(projectRoot.appendingPathComponent("work/BreezeMLX/cache", isDirectory: true))
        }
        for cacheRoot in cacheCandidates {
            let repoDir = hubRepoFolder(in: cacheRoot)
            let snapshotsDir = repoDir.appendingPathComponent("snapshots", isDirectory: true)
            let refMain = repoDir.appendingPathComponent("refs/main")
            if let rev = try? String(contentsOf: refMain, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               !rev.isEmpty {
                let candidate = snapshotsDir.appendingPathComponent(rev, isDirectory: true)
                if isCompleteModelSnapshot(candidate, minimumMainWeightsBytes: minimumMainWeightsBytes, fileManager: fileManager) {
                    return cacheRoot
                }
            }
            if let entries = try? fileManager.contentsOfDirectory(at: snapshotsDir, includingPropertiesForKeys: nil) {
                for entry in entries where isCompleteModelSnapshot(entry, minimumMainWeightsBytes: minimumMainWeightsBytes, fileManager: fileManager) {
                    return cacheRoot
                }
            }
        }
        return nil
    }

    private let lock = NSLock()
    private var process: Process?
    private var ready = false
    private var lastHealthyAt: Date?
    private var lastHealthyBaseURL: String = ""
    private var isBooting = false
    private var lastLaunchFailureAt: Date?
    private var logHandle: FileHandle?
    private var pendingWaiters: [(Bool) -> Void] = []

    private init() {}

    /// Locate workspace root even if the app bundle or executable is launched from another path.
    public static func discoverProjectRoot(
        bundleURL: URL = Bundle.main.bundleURL,
        currentDirectoryPath: String = FileManager.default.currentDirectoryPath,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        if let envRoot = environment["ONEBYONE_ROOT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envRoot.isEmpty {
            let envURL = URL(fileURLWithPath: envRoot)
            if fm.fileExists(atPath: envURL.appendingPathComponent("work/BreezeMLX/start.command").path) {
                return envURL
            }
        }

        let seeds = [
            bundleURL,
            URL(fileURLWithPath: currentDirectoryPath, isDirectory: true)
        ]
        for seed in seeds {
            var cursor = seed.standardizedFileURL
            for _ in 0..<8 {
                let marker = cursor.appendingPathComponent("work/BreezeMLX/start.command").path
                if fm.fileExists(atPath: marker) {
                    return cursor
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
        }
        return nil
    }

    var isServiceInstalled: Bool {
        guard let root = Self.discoverProjectRoot() else { return false }
        let fm = FileManager.default
        let script = root.appendingPathComponent("work/BreezeMLX/start.command").path
        let venvPython = root.appendingPathComponent("work/gust-breeze-tts-2-mlx-server/.venv/bin/python").path
        return fm.fileExists(atPath: script) && fm.fileExists(atPath: venvPython)
    }

    static func healthURL(for baseURLString: String) -> URL {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = URL(string: trimmed) ?? URL(string: defaultBaseURL)!
        return base.appendingPathComponent("health")
    }

    public func ensureRunning() {
        whenReady(baseURL: Self.defaultBaseURL) { _ in }
    }

    public func invalidateReadiness() {
        lock.lock()
        ready = false
        lastHealthyAt = nil
        lock.unlock()
    }

    public func whenReady(baseURL: String = BreezeServer.defaultBaseURL, completion: @escaping (Bool) -> Void) {
        let normalizedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        let isCachedReady = ready
            && lastHealthyBaseURL == normalizedBase
            && (lastHealthyAt.map { Date().timeIntervalSince($0) < 45.0 } ?? false)
        lock.unlock()
        if isCachedReady {
            completion(true)
            return
        }

        let probeURL = Self.healthURL(for: baseURL)
        probeHealth(url: probeURL) { [weak self] healthy in
            guard let self else {
                completion(false)
                return
            }
            if healthy {
                self.lock.lock()
                self.ready = true
                self.lastHealthyAt = Date()
                self.lastHealthyBaseURL = normalizedBase
                self.lastLaunchFailureAt = nil
                self.lock.unlock()
                completion(true)
                return
            }

            guard self.isServiceInstalled else {
                self.lock.lock()
                self.ready = false
                self.lock.unlock()
                completion(false)
                return
            }

            self.lock.lock()
            if let failedAt = self.lastLaunchFailureAt,
               Date().timeIntervalSince(failedAt) < Self.failureCooldownSeconds {
                self.lock.unlock()
                completion(false)
                return
            }
            self.pendingWaiters.append(completion)
            let shouldStart = !self.isBooting
            if shouldStart {
                self.isBooting = true
            }
            self.lock.unlock()

            if shouldStart {
                self.launchAndPoll(probeURL: probeURL, attemptsLeft: Self.maxStartupAttempts)
            }
        }
    }

    private func probeHealth(url: URL, completion: @escaping (Bool) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.0
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let statusOK = (response as? HTTPURLResponse)?.statusCode == 200
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let healthy = statusOK && (body.contains("\"status\":\"ok\"") || body.contains("\"status\": \"ok\""))
            DispatchQueue.main.async {
                completion(healthy)
            }
        }.resume()
    }

    private func launchAndPoll(probeURL: URL, attemptsLeft: Int) {
        if startProcessIfNeeded() == false {
            finishBooting(success: false, recordFailureCooldown: true)
            return
        }
        pollUntilReady(probeURL: probeURL, attemptsLeft: attemptsLeft)
    }

    private func startProcessIfNeeded() -> Bool {
        lock.lock()
        if process?.isRunning == true {
            lock.unlock()
            return true
        }
        lock.unlock()

        guard let root = Self.discoverProjectRoot(), isServiceInstalled else {
            return false
        }
        let script = root.appendingPathComponent("work/BreezeMLX/start.command").path
        let logDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/同桌老师", isDirectory: true)
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        let logPath = logDir.appendingPathComponent("breeze-mlx-server.log").path
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = FileHandle(forWritingAtPath: logPath) else {
            NSLog("Breeze MLX service log unavailable")
            return false
        }
        handle.seekToEndOfFile()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [script]
        task.currentDirectoryURL = root
        var env = ProcessInfo.processInfo.environment
        let hfHomeURL = Self.resolveExistingModelCacheRoot() ?? Self.appSupportModelCacheRoot
        env["HF_HOME"] = hfHomeURL.path
        task.environment = env
        task.standardOutput = handle
        task.standardError = handle
        do {
            try task.run()
            lock.lock()
            process = task
            try? logHandle?.close()
            logHandle = handle
            lock.unlock()
            NSLog("Breeze MLX service launched: \(task.processIdentifier)")
            return true
        } catch {
            try? handle.close()
            NSLog("Breeze MLX service failed: \(error.localizedDescription)")
            return false
        }
    }

    private func pollUntilReady(probeURL: URL, attemptsLeft: Int) {
        lock.lock()
        let stillBooting = isBooting
        lock.unlock()
        guard stillBooting else { return }

        guard attemptsLeft > 0 else {
            NSLog("Breeze MLX service startup timed out")
            finishBooting(success: false, recordFailureCooldown: true)
            return
        }

        probeHealth(url: probeURL) { [weak self] healthy in
            guard let self else { return }
            if healthy {
                self.finishBooting(success: true, recordFailureCooldown: false)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    self?.pollUntilReady(probeURL: probeURL, attemptsLeft: attemptsLeft - 1)
                }
            }
        }
    }

    private func finishBooting(success: Bool, recordFailureCooldown: Bool) {
        lock.lock()
        ready = success
        isBooting = false
        if recordFailureCooldown {
            lastLaunchFailureAt = Date()
        } else if success {
            lastLaunchFailureAt = nil
        }
        let waiters = pendingWaiters
        pendingWaiters.removeAll()
        lock.unlock()

        for waiter in waiters {
            waiter(success)
        }
    }

    public func stop() {
        lock.lock()
        let task = process
        let handle = logHandle
        let waiters = pendingWaiters
        process = nil
        logHandle = nil
        ready = false
        isBooting = false
        pendingWaiters.removeAll()
        lock.unlock()

        task?.terminate()
        try? handle?.close()
        for waiter in waiters {
            waiter(false)
        }
    }
}

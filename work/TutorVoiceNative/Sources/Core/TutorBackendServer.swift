import Foundation
import Security

/// Manages discovery, health probing, and lifecycle of the local TutorBackend HTTP service (port 8787).
public final class TutorBackendServer {
    public static let shared = TutorBackendServer()

    public static let defaultBaseURL = "http://127.0.0.1:8787"
    public static let defaultTurnEndpoint = "http://127.0.0.1:8787/v1/lesson/turn"
    private static let defaultPort = 8787
    private static let maxStartupAttempts = 20
    private static let failureCooldownSeconds: TimeInterval = 8

    struct HealthStatus {
        let healthy: Bool
        let gatewayConfigured: Bool
        let defaultModel: String
    }

    private let lock = NSLock()
    private var process: Process?
    private var logHandle: FileHandle?
    private var isBooting = false
    private var lastLaunchFailureAt: Date?
    private var managedSessionToken: String = TutorBackendServer.generateRandomToken()
    private var runningConfigSignature: String = ""
    private var pendingWaiters: [(HealthStatus) -> Void] = []

    private init() {}

    static func generateRandomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isManagedLoopbackURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost" || host == "::1" else {
            return false
        }
        return (url.port ?? defaultPort) == defaultPort
    }

    static func healthURL(for endpointURL: URL) -> URL? {
        guard var comps = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else { return nil }
        comps.path = "/health"
        comps.query = nil
        comps.fragment = nil
        return comps.url
    }

    static func discoverBackendScript(
        bundleResourceURL: URL? = Bundle.main.resourceURL,
        bundleURL: URL = Bundle.main.bundleURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        if let envScript = environment["TUTOR_BACKEND_SCRIPT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envScript.isEmpty {
            let envURL = URL(fileURLWithPath: envScript)
            if fm.fileExists(atPath: envURL.path) {
                return envURL
            }
        }
        if let bundledScript = bundleResourceURL?.appendingPathComponent("TutorBackend/server.py"),
           fm.fileExists(atPath: bundledScript.path) {
            return bundledScript
        }
        if let root = BreezeServer.discoverProjectRoot() {
            let candidate = root.appendingPathComponent("work/TutorBackend/server.py")
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        var cursor = bundleURL.standardizedFileURL
        for _ in 0..<8 {
            let candidate = cursor.appendingPathComponent("work/TutorBackend/server.py")
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        return nil
    }

    static func discoverPython3Executable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> String? {
        var candidates: [String] = []
        if let explicit = environment["TUTOR_PYTHON"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicit.isEmpty {
            candidates.append(explicit)
        }
        if let root = BreezeServer.discoverProjectRoot() {
            candidates.append(root.appendingPathComponent("work/TutorBackend/.venv/bin/python3").path)
            candidates.append(root.appendingPathComponent("work/TutorBackend/.venv/bin/python").path)
            candidates.append(root.appendingPathComponent("work/gust-breeze-tts-2-mlx-server/.venv/bin/python").path)
        }
        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(String(dir) + "/python3")
            }
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
            "/usr/bin/python3"
        ])
        var seen = Set<String>()
        for path in candidates where seen.insert(path).inserted {
            if fileManager.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    var isServiceInstalled: Bool {
        guard let script = Self.discoverBackendScript(),
              Self.discoverPython3Executable() != nil else { return false }
        return FileManager.default.fileExists(atPath: script.path)
    }

    public func authToken(for url: URL, explicitSessionToken: String) -> String {
        let trimmed = explicitSessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        guard Self.isManagedLoopbackURL(url) else {
            return ""
        }
        lock.lock()
        let token = managedSessionToken
        lock.unlock()
        return token
    }

    private static func configSignature(for settings: VoiceSettings) -> String {
        let cleanToken = settings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLLM = settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = settings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCloudTTS = settings.cloudTTSEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        return [cleanToken, cleanKey, cleanLLM, cleanModel, cleanCloudTTS].joined(separator: "|")
    }

    func whenReady(
        endpointURL: URL = URL(string: TutorBackendServer.defaultTurnEndpoint)!,
        settings: VoiceSettings,
        completion: @escaping (HealthStatus) -> Void
    ) {
        guard let healthURL = Self.healthURL(for: endpointURL) else {
            completion(HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: ""))
            return
        }

        let desiredSignature = Self.configSignature(for: settings)
        let isManagedLoopback = Self.isManagedLoopbackURL(endpointURL)

        lock.lock()
        let runningManaged = (process?.isRunning == true)
        let needsRestart = isManagedLoopback && runningManaged && runningConfigSignature != desiredSignature
        lock.unlock()

        if needsRestart {
            stop()
        }

        probeHealth(url: healthURL) { [weak self] status in
            guard let self else {
                completion(HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: ""))
                return
            }
            if status.healthy {
                self.lock.lock()
                self.lastLaunchFailureAt = nil
                self.lock.unlock()
                completion(status)
                return
            }

            guard isManagedLoopback, self.isServiceInstalled else {
                completion(status)
                return
            }

            self.lock.lock()
            if let failedAt = self.lastLaunchFailureAt,
               Date().timeIntervalSince(failedAt) < Self.failureCooldownSeconds {
                self.lock.unlock()
                completion(HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: ""))
                return
            }
            self.pendingWaiters.append(completion)
            let shouldStart = !self.isBooting
            if shouldStart {
                self.isBooting = true
            }
            self.lock.unlock()

            if shouldStart {
                self.launchAndPoll(healthURL: healthURL, settings: settings, attemptsLeft: Self.maxStartupAttempts)
            }
        }
    }

    func probeHealth(url: URL, completion: @escaping (HealthStatus) -> Void) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.2
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            var ok = false
            var gatewayConfigured = false
            var defaultModel = ""
            if code == 200, let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                ok = (json["status"] as? String) == "ok"
                gatewayConfigured = (json["gateway_configured"] as? Bool) ?? false
                defaultModel = (json["default_model"] as? String) ?? ""
            }
            DispatchQueue.main.async {
                completion(HealthStatus(healthy: ok, gatewayConfigured: gatewayConfigured, defaultModel: defaultModel))
            }
        }.resume()
    }

    private func launchAndPoll(healthURL: URL, settings: VoiceSettings, attemptsLeft: Int) {
        if !startProcessIfNeeded(settings: settings) {
            finishBooting(status: HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: ""), failed: true)
            return
        }
        pollUntilReady(healthURL: healthURL, attemptsLeft: attemptsLeft)
    }

    private func startProcessIfNeeded(settings: VoiceSettings) -> Bool {
        lock.lock()
        if process?.isRunning == true {
            lock.unlock()
            return true
        }
        lock.unlock()

        guard let scriptURL = Self.discoverBackendScript(),
              let pythonPath = Self.discoverPython3Executable() else {
            return false
        }

        let logDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/同桌老师", isDirectory: true)
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        let logPath = logDir.appendingPathComponent("tutor-backend.log").path
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = FileHandle(forWritingAtPath: logPath) else {
            return false
        }
        handle.seekToEndOfFile()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: pythonPath)
        task.arguments = ["-u", scriptURL.path]
        task.currentDirectoryURL = scriptURL.deletingLastPathComponent()

        var env = ProcessInfo.processInfo.environment
        env["TUTOR_HOST"] = "127.0.0.1"
        env["TUTOR_PORT"] = String(Self.defaultPort)

        let explicitToken = settings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        if managedSessionToken.isEmpty {
            managedSessionToken = Self.generateRandomToken()
        }
        let effectiveToken = explicitToken.isEmpty ? managedSessionToken : explicitToken
        lock.unlock()
        env["TUTOR_SESSION_TOKEN"] = effectiveToken

        let apiKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            env["GLM_API_KEY"] = apiKey
            env["OPENAI_API_KEY"] = apiKey
        }
        let llmURL = settings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsedLLM = URL(string: llmURL),
           isSecureOrLoopback(parsedLLM),
           !Self.isManagedLoopbackURL(parsedLLM) {
            env["GLM_BASE_URL"] = llmURL
        }
        let cleanModel = settings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanModel.isEmpty {
            env["GLM_MODEL"] = cleanModel
        }
        let cloudTTS = settings.cloudTTSEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsedTTS = URL(string: cloudTTS),
           isSecureOrLoopback(parsedTTS),
           !Self.isManagedLoopbackURL(parsedTTS) {
            env["CLOUD_TTS_URL"] = cloudTTS
        }

        task.environment = env
        task.standardOutput = handle
        task.standardError = handle

        do {
            try task.run()
            lock.lock()
            process = task
            runningConfigSignature = Self.configSignature(for: settings)
            try? logHandle?.close()
            logHandle = handle
            lock.unlock()
            NSLog("TutorBackend service launched: \(task.processIdentifier)")
            return true
        } catch {
            try? handle.close()
            NSLog("TutorBackend service failed: \(error.localizedDescription)")
            return false
        }
    }

    private func pollUntilReady(healthURL: URL, attemptsLeft: Int) {
        lock.lock()
        let stillBooting = isBooting
        lock.unlock()
        guard stillBooting else { return }

        guard attemptsLeft > 0 else {
            finishBooting(status: HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: ""), failed: true)
            return
        }

        probeHealth(url: healthURL) { [weak self] status in
            guard let self else { return }
            if status.healthy {
                self.finishBooting(status: status, failed: false)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.pollUntilReady(healthURL: healthURL, attemptsLeft: attemptsLeft - 1)
                }
            }
        }
    }

    private func finishBooting(status: HealthStatus, failed: Bool) {
        lock.lock()
        isBooting = false
        lastLaunchFailureAt = failed ? Date() : nil
        let waiters = pendingWaiters
        pendingWaiters.removeAll()
        lock.unlock()

        for waiter in waiters {
            waiter(status)
        }
    }

    public func stop() {
        lock.lock()
        let task = process
        let handle = logHandle
        let waiters = pendingWaiters
        process = nil
        logHandle = nil
        isBooting = false
        runningConfigSignature = ""
        pendingWaiters.removeAll()
        lock.unlock()

        task?.terminate()
        try? handle?.close()
        let stopped = HealthStatus(healthy: false, gatewayConfigured: false, defaultModel: "")
        for waiter in waiters {
            waiter(stopped)
        }
    }
}

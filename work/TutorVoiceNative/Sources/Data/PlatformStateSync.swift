import Foundation

/// Contract v3 · client-side state sync for `POST/GET /v1/state/sync`.
///
/// Semantics:
/// - `syncUp` sends the local snapshot with optimistic concurrency (`expected_version`).
///   A `409 version_conflict` is resolved deterministically: the server copy wins, it is
///   written back into the local state, and the completion reports `.conflictResolved`.
/// - `syncDown` fetches the server snapshot; when the server has a newer version it is
///   persisted locally and returned, otherwise the local state is kept.
/// - All completions are delivered on the main queue and never throw.
enum PlatformStateSyncOutcome: Equatable {
    /// Uploaded successfully; `version` is the new server version.
    case uploaded(version: Int)
    /// Server had no snapshot yet; the local state was created server-side.
    case created(version: Int)
    /// Local state was stale; the server snapshot replaced it.
    case conflictResolved(version: Int)
    /// Downloaded server snapshot into local state.
    case downloaded(version: Int)
    /// Local state already current (or server empty) — nothing changed.
    case upToDate(version: Int)
    /// Network / auth / protocol failure; local state untouched.
    case failed(String)
}

enum PlatformStateSyncError: Error {
    case invalidEndpoint
    case unauthorized
    case http(Int)
    case decoding
    case transport(String)
}

extension PlatformStateStore {
    /// Convenience: uploads the on-disk snapshot.
    static func syncUp(token: String = "", completion: @escaping (PlatformStateSyncOutcome) -> Void) {
        guard let state = load() else {
            DispatchQueue.main.async { completion(.failed("no-local-state")) }
            return
        }
        syncUp(state, token: token, completion: completion)
    }

    /// Convenience: adopts the server snapshot when it is newer than the on-disk one (or when no local file exists yet).
    static func syncDown(token: String = "", completion: @escaping (PlatformStateSyncOutcome) -> Void) {
        resolveConflictDown(
            endpoint: defaultSyncEndpoint(),
            token: token,
            userID: "default",
            current: load(),
            forceAdoptServer: false,
            stateFileURL: nil,
            session: .shared,
            completion: completion
        )
    }

    /// Default sync endpoint: configured HTTPS remote backend or managed loopback backend (`127.0.0.1:8787`).
    static func defaultSyncEndpoint(settings: VoiceSettings? = nil) -> URL? {
        if let raw = settings?.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw),
           isSecureOrLoopback(url) {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.path = "/v1/state/sync"
            components?.query = nil
            return components?.url
        }
        return URL(string: "http://127.0.0.1:8787/v1/state/sync")
    }

    /// Merges server-authoritative snapshot with non-overlapping local course records so 409 conflict
    /// resolution never discards progress/transcripts/custom courses recorded offline in other subjects.
    static func mergePersistedStates(local: PersistedPlatformState, server: PersistedPlatformState) -> PersistedPlatformState {
        var merged = server
        for (courseID, modules) in local.enabledModulesByCourse where merged.enabledModulesByCourse[courseID] == nil {
            merged.enabledModulesByCourse[courseID] = modules
        }
        for (courseID, progress) in local.progressByCourse where merged.progressByCourse[courseID] == nil {
            merged.progressByCourse[courseID] = progress
        }
        for (courseID, entries) in local.dialogueByCourse where merged.dialogueByCourse[courseID] == nil {
            merged.dialogueByCourse[courseID] = entries
        }
        for (courseID, genes) in local.errorGeneByCourse where merged.errorGeneByCourse[courseID] == nil {
            merged.errorGeneByCourse[courseID] = genes
        }
        let existingCourseIDs = Set(merged.customCourses.map(\.id))
        for custom in local.customCourses where !existingCourseIDs.contains(custom.id) {
            merged.customCourses.append(custom)
        }
        return merged
    }

    private static func makeRequest(
        endpoint: URL,
        method: String,
        token: String,
        body: Data? = nil
    ) -> URLRequest {
        var req = URLRequest(url: endpoint, timeoutInterval: 8.0)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let bearer = token.isEmpty
            ? TutorBackendServer.shared.authToken(for: endpoint, explicitSessionToken: "")
            : token
        if !bearer.isEmpty {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = body
        return req
    }

    /// Serialises the payload the backend expects: `{user_id, expected_version, state}`.
    static func syncUpPayload(from state: PersistedPlatformState, userID: String = "default") -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let stateData = try? encoder.encode(state),
              let stateObject = try? JSONSerialization.jsonObject(with: stateData) else {
            return nil
        }
        let payload: [String: Any] = [
            "user_id": userID,
            "expected_version": state.stateSyncVersion,
            "state": stateObject
        ]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    /// Uploads the local snapshot. On `409` the server copy wins and is written back locally.
    static func syncUp(
        _ state: PersistedPlatformState,
        endpoint: URL? = nil,
        token: String = "",
        userID: String = "default",
        stateFileURL: URL? = nil,
        session: URLSession = .shared,
        completion: @escaping (PlatformStateSyncOutcome) -> Void
    ) {
        guard let url = endpoint ?? defaultSyncEndpoint() else {
            DispatchQueue.main.async { completion(.failed("invalid-endpoint")) }
            return
        }
        guard let body = syncUpPayload(from: state, userID: userID) else {
            DispatchQueue.main.async { completion(.failed("encode-failed")) }
            return
        }
        let request = makeRequest(endpoint: url, method: "POST", token: token, body: body)
        session.dataTask(with: request) { data, response, error in
            if let error {
                DispatchQueue.main.async { completion(.failed(error.localizedDescription)) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200, 201:
                var version = state.stateSyncVersion + 1
                if let data,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let serverVersion = obj["version"] as? Int {
                    version = serverVersion
                }
                var updated = state
                updated.stateSyncVersion = version
                save(updated, to: stateFileURL)
                DispatchQueue.main.async {
                    completion(state.stateSyncVersion == 0 ? .created(version: version) : .uploaded(version: version))
                }
            case 409:
                // Conflict: the server is authoritative. Adopt it and write it back locally unconditionally.
                resolveConflictDown(
                    endpoint: url,
                    token: token,
                    userID: userID,
                    current: state,
                    forceAdoptServer: true,
                    stateFileURL: stateFileURL,
                    session: session
                ) { outcome in
                    switch outcome {
                    case .downloaded(let version), .upToDate(let version):
                        completion(.conflictResolved(version: version))
                    case .failed(let reason):
                        completion(.failed(reason))
                    default:
                        completion(.failed("conflict-unresolved"))
                    }
                }
            case 401, 403:
                DispatchQueue.main.async { completion(.failed("unauthorized")) }
            default:
                DispatchQueue.main.async { completion(.failed("http-\(status)")) }
            }
        }.resume()
    }

    /// Downloads the server snapshot and adopts it when it is newer than the local one.
    static func syncDown(
        current: PersistedPlatformState,
        endpoint: URL? = nil,
        token: String = "",
        userID: String = "default",
        stateFileURL: URL? = nil,
        session: URLSession = .shared,
        completion: @escaping (PlatformStateSyncOutcome) -> Void
    ) {
        resolveConflictDown(
            endpoint: endpoint ?? defaultSyncEndpoint(),
            token: token,
            userID: userID,
            current: current,
            forceAdoptServer: false,
            stateFileURL: stateFileURL,
            session: session,
            completion: completion
        )
    }

    private static func resolveConflictDown(
        endpoint: URL?,
        token: String,
        userID: String,
        current: PersistedPlatformState? = nil,
        forceAdoptServer: Bool = false,
        stateFileURL: URL? = nil,
        session: URLSession = .shared,
        completion: @escaping (PlatformStateSyncOutcome) -> Void
    ) {
        guard let url = endpoint else {
            DispatchQueue.main.async { completion(.failed("invalid-endpoint")) }
            return
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var items = components?.queryItems ?? []
        items.removeAll { $0.name == "user_id" }
        items.append(URLQueryItem(name: "user_id", value: userID))
        components?.queryItems = items
        guard let finalURL = components?.url else {
            DispatchQueue.main.async { completion(.failed("invalid-endpoint")) }
            return
        }
        let request = makeRequest(endpoint: finalURL, method: "GET", token: token)
        session.dataTask(with: request) { data, response, error in
            if let error {
                DispatchQueue.main.async { completion(.failed(error.localizedDescription)) }
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data else {
                DispatchQueue.main.async { completion(.failed("http-\(status)")) }
                return
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion(.failed("decode-failed")) }
                return
            }
            let serverVersion = (obj["version"] as? Int) ?? 0
            guard let stateObject = obj["state"] as? [String: Any],
                  JSONSerialization.isValidJSONObject(stateObject),
                  let stateData = try? JSONSerialization.data(withJSONObject: stateObject) else {
                DispatchQueue.main.async {
                    completion(current == nil ? .failed("no-server-state") : .upToDate(version: serverVersion))
                }
                return
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard var decoded = try? decoder.decode(PersistedPlatformState.self, from: stateData) else {
                DispatchQueue.main.async { completion(.failed("decode-failed")) }
                return
            }
            let storedLocal = load(from: stateFileURL)
            let localVersion = current?.stateSyncVersion ?? (storedLocal?.stateSyncVersion ?? 0)
            let hasLocalSnapshot = current != nil || storedLocal != nil
            guard forceAdoptServer || !hasLocalSnapshot || serverVersion > localVersion else {
                DispatchQueue.main.async { completion(.upToDate(version: localVersion)) }
                return
            }
            if forceAdoptServer, let localState = current {
                decoded = mergePersistedStates(local: localState, server: decoded)
            }
            decoded.stateSyncVersion = serverVersion
            save(decoded, to: stateFileURL)
            DispatchQueue.main.async { completion(.downloaded(version: serverVersion)) }
        }.resume()
    }
}

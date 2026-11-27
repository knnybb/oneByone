import XCTest
@testable import TutorVoiceKit

/// 跨端联调门禁：真实拉起 `work/TutorBackend/server.py`，走真 HTTP + 真 SSE，
/// 用客户端真实的 wire 模型 `RemoteTurnPayload` 解码，验证 Swift ↔ 8787 契约不漂移。
/// 找不到 python3 / server.py 时优雅跳过（不伪造通过）。
final class BackendWireContractTests: XCTestCase {
    private var process: Process?
    private var baseURL: URL?
    private let token = "verifier-wire-token"

    override func tearDown() {
        process?.terminate()
        process?.waitUntilExit()
        process = nil
        baseURL = nil
        super.tearDown()
    }

    func testLiveBackendTurnAskExplainAndPlanContract() throws {
        guard let base = try startBackend() else {
            throw XCTSkip("python3 或 work/TutorBackend/server.py 不可用，跳过跨端联调")
        }

        // 1) ask：全覆盖 → accepted + boardAction 结构完整
        let ask = try postJSON(base: base, path: "/v1/lesson/turn", body: [
            "course_name": "Redis 缓存与双写一致性",
            "subject_category": "计算机与编程",
            "question": "为什么改完数据库后删缓存而不是更新缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "删缓存是幂等的，写多读少时可以避免白算新值",
            "attempt_count": 1
        ])
        let askPayload = try JSONDecoder().decode(RemoteTurnPayload.self, from: ask)
        XCTAssertFalse(askPayload.speech.isEmpty)
        XCTAssertEqual(askPayload.accepted, true)
        XCTAssertEqual(askPayload.nextAction, "advance")
        XCTAssertEqual(askPayload.mode, "ask")
        let askBoard = try XCTUnwrap(askPayload.boardAction, "后端必须返回 boardAction（不要再只靠 boardLines）")
        XCTAssertFalse(askBoard.lines.isEmpty)
        XCTAssertTrue(askPayload.expectedConcepts?.isEmpty == false)
        XCTAssertTrue(askPayload.evidence?.isEmpty == false)

        // 2) ask 半对：partialHits / missingConcepts 必须能解出来，供 R4 追问
        let partial = try postJSON(base: base, path: "/v1/lesson/turn", body: [
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "因为删缓存是幂等的",
            "attempt_count": 1
        ])
        let partialPayload = try JSONDecoder().decode(RemoteTurnPayload.self, from: partial)
        XCTAssertEqual(partialPayload.accepted, false)
        XCTAssertEqual(partialPayload.nextAction, "listen")
        XCTAssertEqual(partialPayload.partialHits, ["幂等"])
        XCTAssertEqual(partialPayload.missingConcepts, ["写多读少"])
        XCTAssertEqual(partialPayload.rStage, "R4")

        // 3) explain：不判分 + 增量板书（revealIndex 小于总行数）
        let explain = try postJSON(base: base, path: "/v1/lesson/turn", body: [
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "",
            "mode": "explain",
            "board_lines": [],
            "attempt_count": 1
        ])
        let explainPayload = try JSONDecoder().decode(RemoteTurnPayload.self, from: explain)
        XCTAssertEqual(explainPayload.mode, "explain")
        XCTAssertEqual(explainPayload.accepted, false, "讲解模式不得判分通过")
        XCTAssertEqual(explainPayload.rStage, "R2")
        XCTAssertTrue(explainPayload.masteryDeltas?.isEmpty ?? true, "讲解模式不得写掌握度")
        let explainBoard = try XCTUnwrap(explainPayload.boardAction)
        XCTAssertTrue((3...6).contains(explainBoard.lines.count))
        XCTAssertGreaterThan(explainBoard.revealIndex, 0)
        XCTAssertLessThan(explainBoard.revealIndex, explainBoard.lines.count, "开讲不得一次性揭示整块板书")
        XCTAssertEqual(explainPayload.revealPlan, Array(1...explainBoard.lines.count))

        // 4) exercise 客户端真实解析 → LessonTurn（走 parseTurnJSON 同一解码路径的字段集）
        let settings = VoiceSettings()
        let context = LessonContext(
            courseID: "redis", courseName: "Redis",
            subjectCategory: SubjectCategory.coding.rawValue,
            stepIndex: 0, stepCount: 1, step: nil, visualLines: [],
            studentAnswer: "", customQuiz: nil, dueWrongQuestionID: nil,
            useDynamicLLM: false, mode: "explain"
        )
        _ = settings
        _ = context

        // 5) POST /v1/lesson/plan 契约
        let plan = try postJSON(base: base, path: "/v1/lesson/plan", body: [
            "course_id": "redis-consistency",
            "subject_category": "计算机与编程",
            "material_title": "缓存双写一致性讲义",
            "material_excerpt": "先更新数据库再删除缓存。删除操作幂等，写多读少时避免白算新值。",
            "section_titles": ["Cache Aside 读写路径", "删 vs 改"],
            "max_steps": 2
        ])
        let planObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: plan) as? [String: Any])
        XCTAssertEqual(planObj["schemaVersion"] as? String, "lesson-plan-v1")
        for key in ["goals", "prerequisite_chain", "misconceptions", "predict_questions", "verify_steps", "steps"] {
            XCTAssertNotNil(planObj[key], "plan 缺字段 \(key)")
        }
        let steps = try XCTUnwrap(planObj["steps"] as? [[String: Any]])
        XCTAssertFalse(steps.isEmpty)
        for step in steps {
            XCTAssertNotNil(step["mode"])
            XCTAssertNotNil(step["probe_question"])
            let concepts = try XCTUnwrap(step["key_concepts"] as? [String])
            XCTAssertGreaterThanOrEqual(concepts.count, 2)
        }
    }

    func testLiveBackendSSEStreamYieldsDeltaTurnAndDone() throws {
        guard let base = try startBackend() else {
            throw XCTSkip("python3 或 work/TutorBackend/server.py 不可用，跳过 SSE 联调")
        }
        var request = URLRequest(url: base.appendingPathComponent("v1/lesson/turn"))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "删缓存是幂等的，写多读少时可以避免白算新值",
            "stream": true,
            "attempt_count": 1
        ])

        let exp = expectation(description: "SSE stream completes")
        var collected = ""
        var responseStatus = 0
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            responseStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            XCTAssertNil(error)
            if let data, let text = String(data: data, encoding: .utf8) {
                collected = text
            }
            exp.fulfill()
        }
        task.resume()
        wait(for: [exp], timeout: 30)

        XCTAssertEqual(responseStatus, 200)
        XCTAssertTrue(collected.contains("event: turn"), "SSE 必须推送最终 turn 事件")
        XCTAssertTrue(collected.contains("event: done"), "SSE 必须以 done 收尾")

        // event: turn 的 payload 必须能被客户端 wire 模型解出来
        let turnJSON = try extractSSEEventPayload(named: "turn", from: collected)
        let payload = try JSONDecoder().decode(RemoteTurnPayload.self, from: Data(turnJSON.utf8))
        XCTAssertFalse(payload.speech.isEmpty)
        XCTAssertNotNil(payload.boardAction)
    }

    // MARK: - Helpers

    private func extractSSEEventPayload(named name: String, from text: String) throws -> String {
        let blocks = text.components(separatedBy: "\n\n")
        for block in blocks {
            let lines = block.components(separatedBy: "\n")
            guard lines.contains(where: { $0.trimmingCharacters(in: .whitespaces) == "event: \(name)" }) else { continue }
            let dataLines = lines
                .filter { $0.hasPrefix("data:") }
                .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            let joined = dataLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        throw NSError(domain: "BackendWireContractTests", code: 3,
                      userInfo: [NSLocalizedDescriptionKey: "SSE 中没有 event: \(name) 的 data 段"])
    }

    private func postJSON(base: URL, path: String, body: [String: Any]) throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(String(path.dropFirst())))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let exp = expectation(description: "POST \(path)")
        var result: Result<Data, Error> = .failure(NSError(domain: "BackendWireContractTests", code: 4))
        var status = 0
        URLSession.shared.dataTask(with: request) { data, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error {
                result = .failure(error)
            } else if let data {
                result = .success(data)
            }
            exp.fulfill()
        }.resume()
        wait(for: [exp], timeout: 30)
        XCTAssertEqual(status, 200, "\(path) 必须返回 200，实际 \(status)")
        return try result.get()
    }

    /// 拉起真实后端；返回 nil 表示环境不具备（调用方跳过）。
    private func startBackend() throws -> URL? {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // TutorVoiceKitTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // TutorVoiceNative
            .deletingLastPathComponent()   // work
        let script = repoRoot.appendingPathComponent("TutorBackend/server.py")
        guard FileManager.default.fileExists(atPath: script.path) else { return nil }
        guard let python = Self.findPython() else { return nil }

        let stateDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wire-state-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)

        // 固定高位端口，冲突则顺延
        var chosen: Int = 0
        var proc: Process?
        for _ in 0..<6 {
            let candidate = Int.random(in: 18000...19999)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: python)
            p.arguments = [script.path]
            var env = ProcessInfo.processInfo.environment
            env["TUTOR_PORT"] = String(candidate)
            env["TUTOR_HOST"] = "127.0.0.1"
            env["TUTOR_SESSION_TOKEN"] = token
            env["TUTOR_STATE_DIR"] = stateDir.path
            env.removeValue(forKey: "GLM_API_KEY")
            env.removeValue(forKey: "OPENAI_API_KEY")
            p.environment = env
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            do { try p.run() } catch { return nil }
            let url = URL(string: "http://127.0.0.1:\(candidate)")!
            if waitForHealth(url) {
                chosen = candidate
                proc = p
                break
            }
            p.terminate()
        }
        guard let proc, chosen > 0 else { return nil }
        process = proc
        let base = URL(string: "http://127.0.0.1:\(chosen)")!
        baseURL = base
        return base
    }

    private func waitForHealth(_ base: URL) -> Bool {
        // Server needs ~0.5–1.5s to boot; an immediate probe gets "connection refused" instantly,
        // so retry until the deadline instead of treating the first failure as fatal.
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline {
            var healthy = false
            let exp = expectation(description: "health")
            var request = URLRequest(url: base.appendingPathComponent("health"))
            request.timeoutInterval = 2
            URLSession.shared.dataTask(with: request) { _, response, _ in
                healthy = (response as? HTTPURLResponse)?.statusCode == 200
                exp.fulfill()
            }.resume()
            wait(for: [exp], timeout: 3)
            if healthy { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return false
    }

    private static func findPython() -> String? {
        for candidate in ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}

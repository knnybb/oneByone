import CoreGraphics
import Foundation

// MARK: - Built-in Markdown Vault & Interactive Relationship Graph Service

enum ObsidianNodeKind: String, Codable, Equatable {
    case root = "课程主干"
    case branch = "专题分支"
    case leaf = "核心考点"
    case obsidianNote = "Markdown笔记"
    case wrongQuestion = "错题节点"
    case tag = "标签"
}

enum ObsidianEdgeKind: String, Codable, Equatable {
    case hierarchy
    case wikilink
    case wrongLink
    case tagLink
}

struct ObsidianGraphNode: Identifiable, Equatable {
    var id: String
    var title: String
    var kind: ObsidianNodeKind
    var mastery: MasteryState
    var degree: Int
    var linkedNodeID: String?
    var wrongQuestionID: String?
    var filePath: String?
    var excerpt: String
    var wikiLinks: [String]
    var backlinks: [String]
    var tags: [String]
    /// Contract v5: spaced-repetition schedule and error-gene metadata for learning-aware graph views.
    var dueAt: Date? = nil
    var reviewIntervalDays: Int = 0
    var errorGeneCount: Int = 0
    var errorGeneSummary: String = ""

    var isDueForReview: Bool {
        guard let dueAt else { return false }
        return dueAt <= Date()
    }

    init(
        id: String,
        title: String,
        kind: ObsidianNodeKind,
        mastery: MasteryState,
        degree: Int,
        linkedNodeID: String?,
        wrongQuestionID: String?,
        filePath: String?,
        excerpt: String,
        wikiLinks: [String],
        backlinks: [String],
        tags: [String],
        dueAt: Date? = nil,
        reviewIntervalDays: Int = 0,
        errorGeneCount: Int = 0,
        errorGeneSummary: String = ""
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.mastery = mastery
        self.degree = degree
        self.linkedNodeID = linkedNodeID
        self.wrongQuestionID = wrongQuestionID
        self.filePath = filePath
        self.excerpt = excerpt
        self.wikiLinks = wikiLinks
        self.backlinks = backlinks
        self.tags = tags
        self.dueAt = dueAt
        self.reviewIntervalDays = reviewIntervalDays
        self.errorGeneCount = errorGeneCount
        self.errorGeneSummary = errorGeneSummary
    }
}

struct ObsidianGraphEdge: Identifiable, Equatable {
    var id: String
    var sourceID: String
    var targetID: String
    var kind: ObsidianEdgeKind
    var label: String
}

struct ObsidianGraphSnapshot: Equatable {
    var nodes: [ObsidianGraphNode]
    var edges: [ObsidianGraphEdge]
    var vaultRootPath: String
    var scannedMarkdownCount: Int
    var totalWikiLinkCount: Int
}

struct ObsidianSyncResult: Equatable {
    var vaultRootPath: String
    var courseFolderPath: String
    var writtenFiles: [String]
    var syncedAt: Date
    var totalWikiLinks: Int
}

enum BuiltInNoteCategory: String, Codable, Equatable {
    case overview = "学习总览"
    case wrongQueue = "错题队列"
    case dailyReview = "9节课堂复盘"
    case conceptCard = "概念双链卡"

    var sortPriority: Int {
        switch self {
        case .overview: return 0
        case .wrongQueue: return 1
        case .dailyReview: return 2
        case .conceptCard: return 3
        }
    }
}

struct NoteBacklinkMention: Identifiable, Equatable {
    var id: String { "\(sourcePath)#\(lineNumber)" }
    var sourceTitle: String
    var sourcePath: String
    var lineNumber: Int
    var snippet: String
}

struct BuiltInStudyNote: Identifiable, Equatable {
    var id: String
    var title: String
    var category: BuiltInNoteCategory
    var filePath: String
    var content: String
    var wikiLinks: [String]
    var backlinks: [String]
    var tags: [String]
    var updatedAt: Date
    var courseName: String = ""
    var backlinkMentions: [NoteBacklinkMention] = []
    var unlinkedMentions: [NoteBacklinkMention] = []
}

enum ObsidianVaultService {
    /// Built-in app-managed Markdown notes directory (completely independent from any external Obsidian app).
    static func defaultVaultPath(fileManager: FileManager = .default) -> String {
        if let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return appSupport
                .appendingPathComponent("同桌老师", isDirectory: true)
                .appendingPathComponent("NotesVault", isDirectory: true)
                .path
        }
        return (NSHomeDirectory() as NSString).appendingPathComponent("Documents/同桌老师笔记库")
    }

    static func isLegacyExternalObsidianPath(_ rawPath: String) -> Bool {
        let lower = rawPath.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.contains("/desktop/obsidian")
            || lower.contains("/documents/obsidian-")
            || lower.hasSuffix("/obsidian")
            || lower.hasSuffix("/obsidian/学习笔记")
    }

    static func sanitizeFileComponent(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?*\"<>|\n\r\t")
        let parts = raw.components(separatedBy: invalid)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = parts.joined(separator: "-")
        return joined.isEmpty ? "未命名课程" : joined
    }

    static func canonicalFilePath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func courseFolderURL(for course: SubjectCourse, vaultPath: String) -> URL {
        let rootURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let safeName = sanitizeFileComponent(course.name)
        return rootURL
            .appendingPathComponent("同桌老师", isDirectory: true)
            .appendingPathComponent(safeName, isDirectory: true)
    }

    static func extractWikiLinks(in markdown: String) -> [String] {
        let pattern = #"\[\[([^\[\]|#\n]+)(?:#[^\[\]|\n]*)?(?:\|[^\[\]\n]*)?\]\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
        var seen = Set<String>()
        var results: [String] = []
        for match in regex.matches(in: markdown, range: nsRange) {
            guard match.numberOfRanges >= 2,
                  let range = Range(match.range(at: 1), in: markdown) else { continue }
            let target = markdown[range].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty, seen.insert(target).inserted else { continue }
            results.append(target)
        }
        return results
    }

    static func extractTags(in markdown: String) -> [String] {
        var tags: [String] = []
        var seen = Set<String>()
        func appendTag(_ raw: String) {
            let clean = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#\"'`,.;:"))
            guard !clean.isEmpty, clean.count <= 32, seen.insert(clean.lowercased()).inserted else { return }
            tags.append(clean)
        }

        let lines = markdown.components(separatedBy: .newlines)
        var inFrontmatter = false
        var readingFrontmatterTagList = false
        var inCodeFence = false
        let inlineRegex = try? NSRegularExpression(pattern: #"(?:^|\s)#([A-Za-z0-9_\-\u4e00-\u9fa5][A-Za-z0-9_\-\/\u4e00-\u9fa5]*)"#)

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if idx == 0 && trimmed == "---" {
                inFrontmatter = true
                continue
            }
            if inFrontmatter {
                if trimmed == "---" {
                    inFrontmatter = false
                    readingFrontmatterTagList = false
                    continue
                }
                if trimmed.hasPrefix("tags:") {
                    let after = trimmed.dropFirst("tags:".count).trimmingCharacters(in: .whitespaces)
                    if after.isEmpty {
                        readingFrontmatterTagList = true
                    } else {
                        readingFrontmatterTagList = false
                        let normalized = after
                            .replacingOccurrences(of: "[", with: "")
                            .replacingOccurrences(of: "]", with: "")
                        for item in normalized.components(separatedBy: CharacterSet(charactersIn: ",， ")) {
                            appendTag(item)
                        }
                    }
                    continue
                }
                if readingFrontmatterTagList {
                    if trimmed.hasPrefix("- ") {
                        appendTag(String(trimmed.dropFirst(2)))
                        continue
                    } else if !trimmed.isEmpty {
                        readingFrontmatterTagList = false
                    }
                }
                continue
            }

            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            guard !inCodeFence else { continue }
            let isATXHeading = trimmed.range(of: #"^#{1,6}(\s|$)"#, options: .regularExpression) != nil
            if isATXHeading && !trimmed.contains(" #") {
                continue
            }
            if let inlineRegex {
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                for match in inlineRegex.matches(in: line, range: nsRange) {
                    guard match.numberOfRanges >= 2,
                          let range = Range(match.range(at: 1), in: line) else { continue }
                    let candidate = String(line[range])
                    // Ignore pure hex color strings like #FFFFFF or #1a2b3c
                    if (candidate.count == 3 || candidate.count == 6 || candidate.count == 8),
                       candidate.allSatisfy({ $0.isHexDigit }) {
                        continue
                    }
                    appendTag(candidate)
                }
            }
        }
        return tags
    }

    private static func mergeGraphNode(_ incoming: ObsidianGraphNode, into existing: inout ObsidianGraphNode) {
        if existing.excerpt.isEmpty { existing.excerpt = incoming.excerpt }
        if existing.filePath == nil { existing.filePath = incoming.filePath }
        if let incomingDue = incoming.dueAt {
            if let curDue = existing.dueAt {
                existing.dueAt = min(curDue, incomingDue)
            } else {
                existing.dueAt = incomingDue
            }
        }
        existing.reviewIntervalDays = max(existing.reviewIntervalDays, incoming.reviewIntervalDays)
        existing.errorGeneCount = max(existing.errorGeneCount, incoming.errorGeneCount)
        if existing.errorGeneSummary.isEmpty { existing.errorGeneSummary = incoming.errorGeneSummary }
        for link in incoming.wikiLinks where !existing.wikiLinks.contains(link) {
            existing.wikiLinks.append(link)
        }
        for tag in incoming.tags where !existing.tags.contains(tag) {
            existing.tags.append(tag)
        }
    }

    /// Convenience alias aligned with Contract v5 naming (`buildGraphSnapshot`) for UI & graph callers.
    static func buildGraphSnapshot(
        for course: SubjectCourse,
        materials: [PreparedCourseMaterial] = [],
        vaultPath: String = defaultVaultPath(),
        errorGene: [String: Int] = [:],
        fileManager: FileManager = .default
    ) -> ObsidianGraphSnapshot {
        buildGraph(
            for: course,
            materials: materials,
            vaultPath: vaultPath,
            errorGene: errorGene,
            fileManager: fileManager
        )
    }

    /// Scans matching folders inside the built-in NotesVault plus course knowledge tree,
    /// wrong-question queue, and loaded study materials to build a bi-directional graph.
    static func buildGraph(
        for course: SubjectCourse,
        materials: [PreparedCourseMaterial],
        vaultPath: String,
        errorGene: [String: Int] = [:],
        fileManager: FileManager = .default
    ) -> ObsidianGraphSnapshot {
        var nodesByID: [String: ObsidianGraphNode] = [:]
        var nodeOrder: [String] = []
        var edgesByID: [String: ObsidianGraphEdge] = [:]
        var edgeOrder: [String] = []
        var visitedKnowledgeIDs = Set<String>()

        let activeErrorGene = errorGene.filter { $0.value > 0 && $0.key.lowercased() != "none" }
        let courseErrorTotal = activeErrorGene.values.reduce(0, +)
        let courseErrorSummary = ErrorGeneCatalog.summary(from: activeErrorGene, limit: 2)

        func upsertNode(_ node: ObsidianGraphNode) {
            if nodesByID[node.id] == nil {
                nodeOrder.append(node.id)
                nodesByID[node.id] = node
            } else {
                mergeGraphNode(node, into: &nodesByID[node.id]!)
            }
        }

        func addEdge(sourceID: String, targetID: String, kind: ObsidianEdgeKind, label: String = "") {
            guard sourceID != targetID, nodesByID[sourceID] != nil, nodesByID[targetID] != nil else { return }
            let canonicalA = kind == .hierarchy ? sourceID : min(sourceID, targetID)
            let canonicalB = kind == .hierarchy ? targetID : max(sourceID, targetID)
            let edgeID = "\(kind.rawValue)::\(canonicalA)->\(canonicalB)"
            guard edgesByID[edgeID] == nil else { return }
            edgeOrder.append(edgeID)
            edgesByID[edgeID] = ObsidianGraphEdge(
                id: edgeID,
                sourceID: sourceID,
                targetID: targetID,
                kind: kind,
                label: label
            )
        }

        // 1. Knowledge Tree Hierarchy
        func walkKnowledge(_ node: KnowledgeNode, parentID: String?, depth: Int) {
            guard visitedKnowledgeIDs.insert(node.id).inserted else { return }
            let kind: ObsidianNodeKind = depth == 0 ? .root : (node.children.isEmpty ? .leaf : .branch)
            let inlineLinks = extractWikiLinks(in: "\(node.summary)\n\(node.explainSpeech)\n\(node.boardLines.joined(separator: "\n"))")
            let hasSchedule = node.dueAt != nil || node.reviewStreak > 0
            let attachCourseErrors = (depth == 0 || node.mastery == .needsReview) && courseErrorTotal > 0
            let gNode = ObsidianGraphNode(
                id: node.id,
                title: cleanDisplayTitle(node.title),
                kind: kind,
                mastery: node.mastery,
                degree: 0,
                linkedNodeID: node.id,
                wrongQuestionID: nil,
                filePath: nil,
                excerpt: node.summary.isEmpty ? node.explainSpeech : node.summary,
                wikiLinks: inlineLinks,
                backlinks: [],
                tags: [course.category.rawValue],
                dueAt: node.dueAt,
                reviewIntervalDays: hasSchedule ? max(1, node.reviewIntervalDays) : 0,
                errorGeneCount: attachCourseErrors ? courseErrorTotal : 0,
                errorGeneSummary: attachCourseErrors ? courseErrorSummary : ""
            )
            upsertNode(gNode)
            if let parentID {
                addEdge(sourceID: parentID, targetID: node.id, kind: .hierarchy)
            }
            for child in node.children {
                walkKnowledge(child, parentID: node.id, depth: depth + 1)
            }
        }
        walkKnowledge(course.knowledgeRoot, parentID: nil, depth: 0)

        // 2. Wrong Question Nodes (Only non-dismissed questions)
        let activeWrongs = course.wrongQuestions.filter { !$0.dismissed }
        for item in activeWrongs {
            let wqNodeID = "wq::\(item.id)"
            let inlineLinks = extractWikiLinks(in: "\(item.question)\n\(item.gradingCriteria)")
            let wqErrorCount = !item.resolved
                ? (courseErrorTotal > 0 ? courseErrorTotal : max(1, item.attemptCount))
                : 0
            let wqErrorSummary = !item.resolved
                ? (courseErrorSummary.isEmpty ? "错题待回访" : courseErrorSummary)
                : ""
            upsertNode(ObsidianGraphNode(
                id: wqNodeID,
                title: "⚠️ \(item.code)",
                kind: .wrongQuestion,
                mastery: item.resolved ? .mastered : .needsReview,
                degree: 0,
                linkedNodeID: item.linkedNodeID,
                wrongQuestionID: item.id,
                filePath: nil,
                excerpt: item.question,
                wikiLinks: inlineLinks,
                backlinks: [],
                tags: ["错题队列", item.computedScheduleBadge()],
                dueAt: item.dueAt,
                reviewIntervalDays: item.intervalDays,
                errorGeneCount: wqErrorCount,
                errorGeneSummary: wqErrorSummary
            ))
            let targetID = findBestMatchingNodeID(
                for: "\(item.question) \(item.gradingCriteria)",
                preferredID: item.linkedNodeID,
                in: nodeOrder.compactMap { nodesByID[$0] },
                fallbackID: course.knowledgeRoot.id
            )
            if let targetID {
                addEdge(sourceID: wqNodeID, targetID: targetID, kind: .wrongLink, label: "错题锚点")
                if !item.resolved, var targetNode = nodesByID[targetID] {
                    targetNode.errorGeneCount = max(targetNode.errorGeneCount, wqErrorCount)
                    if targetNode.errorGeneSummary.isEmpty {
                        targetNode.errorGeneSummary = wqErrorSummary
                    }
                    if targetNode.dueAt == nil {
                        targetNode.dueAt = item.dueAt
                        targetNode.reviewIntervalDays = max(targetNode.reviewIntervalDays, item.intervalDays)
                    }
                    nodesByID[targetID] = targetNode
                }
            }
        }

        // 3. Scan Markdown Notes in Built-in NotesVault + Course Materials
        let noteURLs = discoverRelevantMarkdownFiles(for: course, vaultPath: vaultPath, fileManager: fileManager)
        var scannedCount = 0
        var rawNoteLinks: [(sourceNodeID: String, links: [String])] = []

        for url in noteURLs.prefix(48) {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            scannedCount += 1
            let stem = url.deletingPathExtension().lastPathComponent
            let noteID = "obs::\(stem)"
            let links = extractWikiLinks(in: text)
            let tags = extractTags(in: text)
            let preview = extractNotePreview(from: text, fallback: stem)
            upsertNode(ObsidianGraphNode(
                id: noteID,
                title: stem,
                kind: .obsidianNote,
                mastery: stem.contains("错题") ? .needsReview : .mastered,
                degree: 0,
                linkedNodeID: nil,
                wrongQuestionID: nil,
                filePath: url.path,
                excerpt: preview,
                wikiLinks: links,
                backlinks: [],
                tags: tags.isEmpty ? ["Markdown笔记"] : tags
            ))
            addEdge(sourceID: course.knowledgeRoot.id, targetID: noteID, kind: .wikilink, label: "库内笔记")
            rawNoteLinks.append((noteID, links))
        }

        for mat in materials {
            let matLinks = extractWikiLinks(in: mat.content)
            if !matLinks.isEmpty {
                rawNoteLinks.append((course.knowledgeRoot.id, matLinks))
            }
        }

        // 4. Resolve explicit [[WikiLink]] targets -> create bi-directional edges
        var totalWikiLinks = 0
        for (sourceID, links) in rawNoteLinks {
            totalWikiLinks += links.count
            for linkTitle in links {
                if let existingTarget = findNodeByTitleMatch(linkTitle, in: nodeOrder.compactMap { nodesByID[$0] }) {
                    addEdge(sourceID: sourceID, targetID: existingTarget.id, kind: .wikilink, label: "[[\(linkTitle)]]")
                } else if nodesByID.count < 72 {
                    let stubID = "obs::stub::\(sanitizeFileComponent(linkTitle))"
                    upsertNode(ObsidianGraphNode(
                        id: stubID,
                        title: linkTitle,
                        kind: .obsidianNote,
                        mastery: .unlearned,
                        degree: 0,
                        linkedNodeID: nil,
                        wrongQuestionID: nil,
                        filePath: nil,
                        excerpt: "待建 [[WikiLink]] 虚链概念：\(linkTitle)",
                        wikiLinks: [],
                        backlinks: [],
                        tags: ["WikiLink"]
                    ))
                    addEdge(sourceID: sourceID, targetID: stubID, kind: .wikilink, label: "[[\(linkTitle)]]")
                }
            }
        }

        // 5. Semantic cross-links between knowledge nodes sharing domain keywords (forming a connected knowledge web)
        let currentNodes = nodeOrder.compactMap { nodesByID[$0] }
        let knowledgeNodes = currentNodes.filter { $0.kind == .branch || $0.kind == .leaf }
        let keywordSets: [String: Set<String>] = Dictionary(
            uniqueKeysWithValues: knowledgeNodes.map { node in
                let tokens = MaterialPlanner.extractKeywords(from: node.title, contentExcerpt: node.excerpt)
                    .filter { $0.count >= 2 }
                return (node.id, Set(tokens))
            }
        )
        for i in knowledgeNodes.indices {
            for j in (i + 1)..<knowledgeNodes.count {
                let a = knowledgeNodes[i]
                let b = knowledgeNodes[j]
                let setA = keywordSets[a.id] ?? []
                let setB = keywordSets[b.id] ?? []
                let shared = setA.intersection(setB)
                let titleMentions = b.excerpt.localizedCaseInsensitiveContains(a.title) || a.excerpt.localizedCaseInsensitiveContains(b.title)
                if !shared.isEmpty || titleMentions {
                    let label = shared.first ?? "因果互链"
                    addEdge(sourceID: a.id, targetID: b.id, kind: .wikilink, label: label)
                }
            }
        }

        // 5.5 #Tag hub nodes & tagLink edges (for Obsidian-style Graph Filter: toggle #Tags)
        var tagCounts: [String: [String]] = [:]
        for nodeID in nodeOrder {
            guard let gNode = nodesByID[nodeID], gNode.kind != .tag else { continue }
            for rawTag in gNode.tags {
                let cleanTag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanTag.isEmpty, cleanTag != "同桌老师", cleanTag != "Markdown笔记" else { continue }
                tagCounts[cleanTag, default: []].append(nodeID)
            }
        }
        let sortedTags = tagCounts.sorted { lhs, rhs in
            if lhs.value.count != rhs.value.count { return lhs.value.count > rhs.value.count }
            return lhs.key < rhs.key
        }
        for (tagName, memberIDs) in sortedTags.prefix(16) {
            let tagID = "tag::\(tagName)"
            upsertNode(ObsidianGraphNode(
                id: tagID,
                title: "#\(tagName)",
                kind: .tag,
                mastery: .unlearned,
                degree: 0,
                linkedNodeID: nil,
                wrongQuestionID: nil,
                filePath: nil,
                excerpt: "标签聚合节点 · 关联 \(memberIDs.count) 项笔记/考点",
                wikiLinks: [],
                backlinks: [],
                tags: [tagName]
            ))
            for memberID in memberIDs {
                addEdge(sourceID: memberID, targetID: tagID, kind: .tagLink, label: "#\(tagName)")
            }
        }

        // 6. Compute degrees, outgoing wikiLinks & incoming backlinks
        let finalEdges = edgeOrder.compactMap { edgesByID[$0] }
        for edge in finalEdges {
            guard let srcTitle = nodesByID[edge.sourceID]?.title,
                  let dstTitle = nodesByID[edge.targetID]?.title else { continue }
            nodesByID[edge.sourceID]?.degree += 1
            nodesByID[edge.targetID]?.degree += 1
            if edge.kind != .tagLink {
                if let s = nodesByID[edge.sourceID], !s.wikiLinks.contains(dstTitle) {
                    nodesByID[edge.sourceID]?.wikiLinks.append(dstTitle)
                }
                if let t = nodesByID[edge.targetID], !t.backlinks.contains(srcTitle) {
                    nodesByID[edge.targetID]?.backlinks.append(srcTitle)
                }
            }
        }

        let finalNodes = nodeOrder.compactMap { nodesByID[$0] }
        totalWikiLinks = max(totalWikiLinks, finalEdges.filter { $0.kind == .wikilink }.count)

        return ObsidianGraphSnapshot(
            nodes: finalNodes,
            edges: finalEdges,
            vaultRootPath: vaultPath,
            scannedMarkdownCount: scannedCount,
            totalWikiLinkCount: totalWikiLinks
        )
    }

    /// Builds a Vault-wide relationship graph spanning ALL courses and all `.md` files inside the NotesVault.
    static func buildAllCoursesGraph(
        courses: [SubjectCourse],
        materialsByCourse: [String: [PreparedCourseMaterial]],
        vaultPath: String,
        errorGeneByCourse: [String: [String: Int]] = [:],
        fileManager: FileManager = .default
    ) -> ObsidianGraphSnapshot {
        var nodesByID: [String: ObsidianGraphNode] = [:]
        var nodeOrder: [String] = []
        var edgesByID: [String: ObsidianGraphEdge] = [:]
        var edgeOrder: [String] = []
        var totalScanned = 0
        var totalWiki = 0

        func upsertNode(_ node: ObsidianGraphNode) {
            if nodesByID[node.id] == nil {
                nodeOrder.append(node.id)
                var fresh = node
                fresh.degree = 0
                nodesByID[node.id] = fresh
            } else {
                mergeGraphNode(node, into: &nodesByID[node.id]!)
            }
        }

        func addEdge(sourceID: String, targetID: String, kind: ObsidianEdgeKind, label: String = "") {
            guard sourceID != targetID, nodesByID[sourceID] != nil, nodesByID[targetID] != nil else { return }
            let canonicalA = kind == .hierarchy ? sourceID : min(sourceID, targetID)
            let canonicalB = kind == .hierarchy ? targetID : max(sourceID, targetID)
            let edgeID = "\(kind.rawValue)::\(canonicalA)->\(canonicalB)"
            guard edgesByID[edgeID] == nil else { return }
            edgeOrder.append(edgeID)
            edgesByID[edgeID] = ObsidianGraphEdge(id: edgeID, sourceID: sourceID, targetID: targetID, kind: kind, label: label)
        }

        var stubCandidates: [(node: ObsidianGraphNode, edges: [ObsidianGraphEdge])] = []

        for course in courses {
            let snap = buildGraph(
                for: course,
                materials: materialsByCourse[course.id] ?? [],
                vaultPath: vaultPath,
                errorGene: errorGeneByCourse[course.id] ?? [:],
                fileManager: fileManager
            )
            totalScanned += snap.scannedMarkdownCount
            totalWiki += snap.totalWikiLinkCount
            for node in snap.nodes where !node.id.hasPrefix("obs::stub::") {
                upsertNode(node)
            }
            for edge in snap.edges where !edge.sourceID.hasPrefix("obs::stub::") && !edge.targetID.hasPrefix("obs::stub::") {
                addEdge(sourceID: edge.sourceID, targetID: edge.targetID, kind: edge.kind, label: edge.label)
            }
            for stub in snap.nodes where stub.id.hasPrefix("obs::stub::") {
                let relatedEdges = snap.edges.filter { $0.sourceID == stub.id || $0.targetID == stub.id }
                stubCandidates.append((stub, relatedEdges))
            }
        }

        // Cross-resolve [[WikiLinks]] against real nodes across ALL courses first
        let realNodes = nodeOrder.compactMap { nodesByID[$0] }
        for node in realNodes {
            for linkTitle in node.wikiLinks {
                if let match = findNodeByTitleMatch(linkTitle, in: realNodes), match.id != node.id {
                    addEdge(sourceID: node.id, targetID: match.id, kind: .wikilink, label: "[[\(linkTitle)]]")
                }
            }
        }

        // Retain unresolved stubs only when no real node exists anywhere in the global Vault
        for item in stubCandidates {
            if findNodeByTitleMatch(item.node.title, in: realNodes) == nil {
                upsertNode(item.node)
                for edge in item.edges {
                    addEdge(sourceID: edge.sourceID, targetID: edge.targetID, kind: edge.kind, label: edge.label)
                }
            }
        }

        let finalEdges = edgeOrder.compactMap { edgesByID[$0] }
        for id in nodeOrder { nodesByID[id]?.degree = 0 }
        for edge in finalEdges {
            nodesByID[edge.sourceID]?.degree += 1
            nodesByID[edge.targetID]?.degree += 1
        }
        let finalNodes = nodeOrder.compactMap { nodesByID[$0] }

        return ObsidianGraphSnapshot(
            nodes: finalNodes,
            edges: finalEdges,
            vaultRootPath: vaultPath,
            scannedMarkdownCount: totalScanned,
            totalWikiLinkCount: max(totalWiki, finalEdges.filter { $0.kind == .wikilink }.count)
        )
    }

    /// Computes deterministic Force-Directed (Fruchterman-Reingold style) node coordinates inside `canvasSize`.
    static func computeForceDirectedLayout(
        nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge],
        canvasSize: CGSize,
        iterations: Int = 90
    ) -> [String: CGPoint] {
        guard !nodes.isEmpty else { return [:] }
        let width = max(420.0, Double(canvasSize.width))
        let height = max(320.0, Double(canvasSize.height))
        let centerX = width * 0.5
        let centerY = height * 0.5
        let padding = 48.0

        var positions: [String: CGPoint] = [:]
        let count = nodes.count

        for (index, node) in nodes.enumerated() {
            if node.kind == .root {
                positions[node.id] = CGPoint(x: centerX, y: centerY)
            } else {
                let angle = (Double(index) / Double(max(1, count))) * Double.pi * 2.0
                let ringRatio: Double
                switch node.kind {
                case .root: ringRatio = 0.0
                case .branch: ringRatio = 0.24
                case .leaf: ringRatio = 0.39
                case .wrongQuestion: ringRatio = 0.43
                case .obsidianNote: ringRatio = 0.41
                case .tag: ringRatio = 0.46
                }
                let jitter = Double((abs(stableHash(node.id)) % 29) - 14)
                let rx = min(width, height) * ringRatio + jitter
                positions[node.id] = CGPoint(
                    x: centerX + cos(angle) * rx * 1.15,
                    y: centerY + sin(angle) * rx * 0.88
                )
            }
        }

        let area = width * height
        let k = sqrt(area / Double(max(4, count))) * 0.72
        var displacement: [String: CGPoint] = [:]

        for step in 0..<iterations {
            for node in nodes {
                displacement[node.id] = .zero
            }

            // Repulsive forces between all pairs
            for i in 0..<nodes.count {
                let v = nodes[i]
                guard let posV = positions[v.id] else { continue }
                for j in (i + 1)..<nodes.count {
                    let u = nodes[j]
                    guard let posU = positions[u.id] else { continue }
                    let dx = Double(posV.x - posU.x)
                    let dy = Double(posV.y - posU.y)
                    let distSq = max(25.0, dx * dx + dy * dy)
                    let dist = sqrt(distSq)
                    let repulse = (k * k) / dist
                    let fx = (dx / dist) * repulse
                    let fy = (dy / dist) * repulse
                    displacement[v.id] = CGPoint(x: Double(displacement[v.id]!.x) + fx, y: Double(displacement[v.id]!.y) + fy)
                    displacement[u.id] = CGPoint(x: Double(displacement[u.id]!.x) - fx, y: Double(displacement[u.id]!.y) - fy)
                }
            }

            // Attractive spring forces along edges
            for edge in edges {
                guard let posS = positions[edge.sourceID], let posT = positions[edge.targetID] else { continue }
                let dx = Double(posS.x - posT.x)
                let dy = Double(posS.y - posT.y)
                let dist = max(1.0, sqrt(dx * dx + dy * dy))
                let weight: Double = edge.kind == .hierarchy ? 1.15 : 0.72
                let attract = ((dist * dist) / max(1.0, k)) * weight
                let fx = (dx / dist) * attract
                let fy = (dy / dist) * attract
                displacement[edge.sourceID] = CGPoint(x: Double(displacement[edge.sourceID]!.x) - fx, y: Double(displacement[edge.sourceID]!.y) - fy)
                displacement[edge.targetID] = CGPoint(x: Double(displacement[edge.targetID]!.x) + fx, y: Double(displacement[edge.targetID]!.y) + fy)
            }

            // Center gravity + simulated annealing step limit
            let maxStep = max(2.0, 26.0 * (1.0 - Double(step) / Double(max(1, iterations))))
            for node in nodes {
                guard var pos = positions[node.id], var disp = displacement[node.id] else { continue }
                if node.kind == .root {
                    positions[node.id] = CGPoint(x: centerX, y: centerY)
                    continue
                }
                let gx = (centerX - Double(pos.x)) * 0.06
                let gy = (centerY - Double(pos.y)) * 0.06
                disp.x += gx
                disp.y += gy
                let dLen = max(0.001, hypot(Double(disp.x), Double(disp.y)))
                let capped = min(dLen, maxStep)
                pos.x = CGFloat(min(width - padding, max(padding, Double(pos.x) + (Double(disp.x) / dLen) * capped)))
                pos.y = CGFloat(min(height - padding, max(padding, Double(pos.y) + (Double(disp.y) / dLen) * capped)))
                positions[node.id] = pos
            }
        }
        return positions
    }

    /// Generates the 3 interconnected dual-link notes (`学习总览`, `错题队列`, and 9-section daily note)
    /// without duplicating template logic between live in-memory loading and disk persistence.
    private static func buildCoreNotePayloads(
        course: SubjectCourse,
        materials: [PreparedCourseMaterial],
        dialogue: [DialogueEntry],
        boardLines: [String],
        summary: SessionSummary?,
        ownership: OwnershipClaim,
        vaultPath: String,
        snapshot: ObsidianGraphSnapshot? = nil,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [(filename: String, title: String, category: BuiltInNoteCategory, content: String)] {
        let folderURL = courseFolderURL(for: course, vaultPath: vaultPath)

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "zh_CN")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateStr = dateFormatter.string(from: now)
        let shortDate = String(dateStr.suffix(5))

        let safeCourseName = sanitizeFileComponent(course.name)
        let overviewName = "00-\(safeCourseName)-学习总览.md"
        let queueName = "01-\(safeCourseName)-错题队列.md"
        let dailyName = "笔记-\(dateStr)-\(safeCourseName).md"

        let overviewStem = (overviewName as NSString).deletingPathExtension
        let queueStem = (queueName as NSString).deletingPathExtension
        let dailyStem = (dailyName as NSString).deletingPathExtension

        let resolvedSnapshot = snapshot ?? buildGraph(for: course, materials: materials, vaultPath: vaultPath, fileManager: fileManager)
        let flatNodes = flattenKnowledge(course.knowledgeRoot)
        let masteredNodes = flatNodes.filter { $0.mastery == .mastered }
        let reviewNodes = flatNodes.filter { $0.mastery == .needsReview }
        let unlearnedNodes = flatNodes.filter { $0.mastery == .unlearned }

        // 1. 00-学习总览.md
        let nodeRows = flatNodes.map { node in
            let icon = node.mastery == .mastered ? "✅ 已掌握" : (node.mastery == .needsReview ? "⏳ 待巩固" : "⬜ 未开始")
            let title = cleanDisplayTitle(node.title)
            let summaryClean = node.summary.replacingOccurrences(of: "|", with: "｜").replacingOccurrences(of: "\n", with: " ")
            return "| [[\(title)]] | \(icon) | \(summaryClean) |"
        }.joined(separator: "\n")

        let externalLinks = resolvedSnapshot.nodes
            .filter { $0.kind == .obsidianNote }
            .prefix(8)
            .map { "[[\($0.title)]]" }
            .joined(separator: " · ")

        let overviewMD = """
        ---
        tags: [同桌老师, 学习总览, \(sanitizeFileComponent(course.category.rawValue))]
        创建: \(dateStr)
        更新: \(dateStr)
        ---

        > 关联导航：[[首页]] · [[\(overviewStem)]] · [[\(queueStem)]] · [[\(dailyStem)]]

        # \(course.name) · 学习总览

        > [!abstract] 学科主线
        > - **学科分类**：\(course.category.rawValue)
        > - **核心目标**：\(course.subtitle)
        > - **进度统计**：✅ 已掌握 \(masteredNodes.count) · ⏳ 待巩固 \(reviewNodes.count) · ⬜ 未学 \(unlearnedNodes.count)

        ## 🗺 知识节点与掌握度总表

        | 知识节点（双向链接） | 状态 | 一句话核心脉络 |
        |---|---|---|
        \(nodeRows)

        ## 🔗 关联资料与星图节点
        \(externalLinks.isEmpty ? "- [[\(dailyStem)]] · [[\(queueStem)]]" : "- \(externalLinks)")
        """

        // 2. 01-错题队列.md (Strictly obeys R4: question only, no answer leak, 1/3/7 streak 3 -> graduate, dismissed archive)
        let activeItems = SpacedRepetitionScheduler.prioritizeDueQuestions(
            course.wrongQuestions.filter { !$0.dismissed && !$0.resolved },
            now: now
        )
        let graduatedItems = course.wrongQuestions.filter { !$0.dismissed && $0.resolved }
        let dismissedItems = course.wrongQuestions.filter { $0.dismissed }

        let activeRows = activeItems.isEmpty
            ? "| — | 当前无待清错题，保持每日 1/3/7 天回顾即可 | — | — | — |"
            : activeItems.map { item in
                let dueFmt = DateFormatter()
                dueFmt.dateFormat = "MM-dd"
                let dueStr = dueFmt.string(from: item.dueAt)
                let cleanQ = item.question.replacingOccurrences(of: "|", with: "｜").replacingOccurrences(of: "\n", with: " ")
                let linkTag = item.linkedNodeID.flatMap { id in flatNodes.first(where: { $0.id == id }) }.map { "[[\(cleanDisplayTitle($0.title))]]" } ?? "[[\(overviewStem)]]"
                return "| \(item.code) | \(cleanQ) | \(linkTag) | \(dueStr) | **\(item.streakCount)/3** |"
            }.joined(separator: "\n")

        let graduatedRows = graduatedItems.isEmpty
            ? "| — | 暂无连对 3 次出队记录 | — |"
            : graduatedItems.map { item in
                "| \(item.code) | \(item.question.replacingOccurrences(of: "|", with: "｜")) | 连对 \(max(3, item.streakCount))/3 ✅ |"
            }.joined(separator: "\n")

        let dismissedRows = dismissedItems.isEmpty
            ? "| — | 暂无废除考点 | — |"
            : dismissedItems.map { item in
                "| \(item.code) | \(item.question.replacingOccurrences(of: "|", with: "｜")) | \(dateStr) 已废除 |"
            }.joined(separator: "\n")

        let queueMD = """
        ---
        tags: [同桌老师, 错题队列, 间隔复习]
        创建: \(dateStr)
        更新: \(dateStr)
        ---

        > 关联导航：[[首页]] · [[\(overviewStem)]] · [[\(dailyStem)]]

        # \(course.name) · 错题队列

        ## 📐 规则（R4 铁律）
        - **只记问题，不记答案** —— 复习时倒逼自己凭因果链开口回忆，不直接抄答案
        - **1 天 → 3 天 → 7 天间隔重复** —— 连续答对 **3 次** 正式出队；答错则连对归零、当天重清
        - **无效考点直接废除** —— 不产生区分度的死记题直接删，不占宝贵注意力

        ## 🔴 队列（按到期优先级排序）

        | 编号 | 问题（先只看问题 · 不泄答案） | 关联节点 | 下次回访 | 连对 |
        |---|---|---|---|---|
        \(activeRows)

        ## ✅ 已出队（连对 3 次巩固）

        | 编号 | 题目 | 状态 |
        |---|---|---|
        \(graduatedRows)

        ## 🗑 已废除考点（不再考）

        | 编号 | 考点 | 说明 |
        |---|---|---|
        \(dismissedRows)

        ## 🔗 关联
        [[\(overviewStem)]] · [[\(dailyStem)]]
        """

        // 3. 笔记-YYYY-MM-DD-课程名.md (9+1 Section Structured Learning Template)
        let conceptLinks = flatNodes.prefix(8).map { "[[\(cleanDisplayTitle($0.title))]]" }.joined(separator: " · ")
        let knowledgeProse = flatNodes.prefix(6).map { node in
            let title = cleanDisplayTitle(node.title)
            return "### [[\(title)]]（\(node.mastery.rawValue)）\n- **核心脉络**：\(node.summary)\n- **老师语音精讲锚点**：\(node.explainSpeech)"
        }.joined(separator: "\n\n")

        let dialogueBlock = dialogue.isEmpty
            ? "- 尚未开展语音对话"
            : dialogue.suffix(20).map { entry in
                let speaker = entry.role == "tutor" ? "**同桌老师**" : "**我**"
                return "- \(speaker)：\(entry.content)"
            }.joined(separator: "\n")

        let edgeLines = resolvedSnapshot.edges.prefix(20).compactMap { edge -> String? in
            guard let src = resolvedSnapshot.nodes.first(where: { $0.id == edge.sourceID })?.title,
                  let dst = resolvedSnapshot.nodes.first(where: { $0.id == edge.targetID })?.title else { return nil }
            let tag = edge.kind == .wrongLink ? "（错题关联）" : (edge.kind == .wikilink ? "（[[WikiLink]]）" : "（主从分支）")
            return "- [[\(src)]] → [[\(dst)]] \(tag)"
        }.joined(separator: "\n")

        let summarySentence1 = summary.map { "今天在《\($0.courseName)》共作答 \($0.gradedTurns) 轮、答对 \($0.correctTurns) 轮，点亮 +\($0.litNodeCount) 个节点。" }
            ?? "今天在《\(course.name)》推进了核心因果链拆解，已掌握 \(masteredNodes.count)/\(flatNodes.count) 个节点。"
        let summarySentence2 = activeItems.isEmpty
            ? "当前队列暂无积压错题，可按 3 天节律进入下一阶段费曼复述。"
            : "还有 \(activeItems.count) 道错题在 1/3/7 天回访队列（如 \(activeItems.prefix(2).map(\.code).joined(separator: "、"))），下次开课优先清空。"
        let summarySentence3 = summary?.nextPlan ?? "下一步围绕待巩固节点「\(reviewNodes.first.map { cleanDisplayTitle($0.title) } ?? course.name)」先预测、再验证、最后口头认领。"

        let dailyMD = """
        ---
        tags: [同桌老师, 课堂笔记, \(sanitizeFileComponent(course.category.rawValue)), \(shortDate)]
        创建: \(dateStr)
        更新: \(dateStr)
        ---

        > 关联：[[首页]] · [[\(overviewStem)]] · [[\(queueStem)]]
        > 本节核心概念：\(conceptLinks)

        # \(dateStr) · \(course.name)

        ## 1. 今日概览
        - **学科**：\(course.category.rawValue) — \(course.name)
        - **主线目标**：\(course.subtitle)
        - **掌握概览**：✅ 已掌握 \(masteredNodes.count) ｜ ⏳ 待巩固 \(reviewNodes.count) ｜ ⬜ 未学 \(unlearnedNodes.count)

        ## 2. 知识正文与因果链
        \(knowledgeProse)

        ## 3. 动手验证与沙盒记录（R5 先预测再验证）
        - **我独立完成 / 亲手实践**：\(ownership.studentClaimedWork)
        - **老师提供脚手架 / 验证工具**：\(ownership.tutorScaffoldedWork)
        ```text
        \(boardLines.isEmpty ? "（当前板书为空）" : boardLines.joined(separator: "\n"))
        ```

        ## 4. 完成标准与费曼复述检验（R7）
        - 能不看提示词、用自己的大白话讲透任意待清节点的 `前提条件 → 核心机制 → 边界代价`
        - 面对老师反向假设或反例追问时，不把因果顺序说反

        ## 5. 陷阱与反例清单
        > [!warning] 重点防踩坑
        > - 切忌只背单个关键词，必须把「为什么会触发」和「不这样做会怎样」连成一句话
        > - 错题复习严禁先偷看答案，先把自己的预测说出口

        ## 6. 一对一语音问答实录（沉底归档）
        \(dialogueBlock)

        ## 7. 踩坑与错题入队记录
        - 当前队列待清：\(activeItems.count) 题（详见 [[\(queueStem)]]）
        \(activeItems.prefix(5).map { "- **\($0.code)**（连对 \($0.streakCount)/3）：\($0.question)" }.joined(separator: "\n"))

        ## 8. 3 句话极简总结
        1. \(summarySentence1)
        2. \(summarySentence2)
        3. \(summarySentence3)

        ## 9. 关联知识节点图谱
        \(edgeLines)

        ## 10. 个人手写补充与感悟
        <!-- 在此区域手写补充与个人反思：同日多次同步会自动保留本节内容 -->
        """

        let existingDailyURL = folderURL.appendingPathComponent(dailyName)
        var mergedDailyMD = dailyMD
        if let existingDaily = try? String(contentsOf: existingDailyURL, encoding: .utf8) {
            if dialogue.isEmpty,
               let preservedDialogue = extractMarkdownSection(
                   titled: "## 6. 一对一语音问答实录（沉底归档）",
                   from: existingDaily
               ),
               !preservedDialogue.isEmpty,
               !preservedDialogue.contains("尚未开展语音对话") {
                mergedDailyMD = mergedDailyMD.replacingOccurrences(
                    of: "- 尚未开展语音对话",
                    with: preservedDialogue
                )
            }
            if let preservedUserNotes = extractMarkdownSection(
                titled: "## 10. 个人手写补充与感悟",
                from: existingDaily
            ),
               !preservedUserNotes.isEmpty {
                mergedDailyMD = mergedDailyMD.replacingOccurrences(
                    of: "<!-- 在此区域手写补充与个人反思：同日多次同步会自动保留本节内容 -->",
                    with: preservedUserNotes
                )
            }
        }

        return [
            (overviewName, overviewStem, .overview, overviewMD),
            (queueName, queueStem, .wrongQueue, queueMD),
            (dailyName, dailyStem, .dailyReview, mergedDailyMD)
        ]
    }

    /// Writes the 3 interconnected dual-link notes (`学习总览`, `错题队列`, and 9-section daily note)
    /// inside `<vaultPath>/同桌老师/<CourseName>/`.
    static func syncCourseToVault(
        course: SubjectCourse,
        materials: [PreparedCourseMaterial],
        dialogue: [DialogueEntry],
        boardLines: [String],
        summary: SessionSummary?,
        ownership: OwnershipClaim,
        vaultPath: String,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> ObsidianSyncResult {
        let folderURL = courseFolderURL(for: course, vaultPath: vaultPath)
        try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)

        let payloads = buildCoreNotePayloads(
            course: course,
            materials: materials,
            dialogue: dialogue,
            boardLines: boardLines,
            summary: summary,
            ownership: ownership,
            vaultPath: vaultPath,
            now: now,
            fileManager: fileManager
        )

        var writtenPaths: [String] = []
        var writtenWikiLinks = 0
        for item in payloads {
            let targetURL = folderURL.appendingPathComponent(item.filename)
            try item.content.write(to: targetURL, atomically: true, encoding: .utf8)
            writtenPaths.append(targetURL.path)
            writtenWikiLinks += extractWikiLinks(in: item.content).count
        }

        return ObsidianSyncResult(
            vaultRootPath: vaultPath,
            courseFolderPath: folderURL.path,
            writtenFiles: writtenPaths,
            syncedAt: now,
            totalWikiLinks: writtenWikiLinks
        )
    }

    static func classifyNoteCategory(stem: String) -> BuiltInNoteCategory {
        if stem.hasPrefix("00-") && stem.contains("学习总览") { return .overview }
        if stem.hasPrefix("01-") && stem.contains("错题队列") { return .wrongQueue }
        if stem.hasPrefix("笔记-") { return .dailyReview }
        return .conceptCard
    }

    static func defaultConceptNoteMarkdown(
        title: String,
        course: SubjectCourse,
        linkedNode: KnowledgeNode?,
        now: Date = Date()
    ) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd"
        let dateStr = fmt.string(from: now)
        let safeCourseName = sanitizeFileComponent(course.name)
        let overviewStem = "00-\(safeCourseName)-学习总览"
        let anchorLink = linkedNode.map { "[[\(cleanDisplayTitle($0.title))]]" } ?? "[[\(cleanDisplayTitle(course.knowledgeRoot.title))]]"
        let summaryText = linkedNode?.summary ?? "用自己的大白话写出核心因果链：前提条件 → 核心机制 → 边界代价。"
        let explainText = linkedNode?.explainSpeech ?? "结合今天课堂提问或错题实例，梳理为什么会发生、不这样会有什么代价。"

        return """
        ---
        tags: [同桌老师, 概念双链卡, \(sanitizeFileComponent(course.category.rawValue))]
        创建: \(dateStr)
        更新: \(dateStr)
        ---

        > 关联导航：[[\(overviewStem)]] · \(anchorLink)

        # \(title)

        > [!abstract] 一句话核心定位
        > \(summaryText)

        ## 1. 因果链推导（前提条件 → 核心机制 → 边界代价）
        - **前提条件**：
        - **核心机制**：\(explainText)
        - **边界代价**：

        ## 2. 反向思考与易混对比
        - 如果条件反转会怎样：

        ## 3. 双向链接网络（[[WikiLink]]）
        - 关联锚点：\(anchorLink) · [[\(overviewStem)]]
        """
    }

    /// Loads all built-in dual-link notes for the course (auto-bootstrapping the 3 core notes)
    /// and cross-computes outgoing `[[WikiLink]]` references and incoming `backlinks`.
    static func loadCourseNotes(
        for course: SubjectCourse,
        materials: [PreparedCourseMaterial],
        dialogue: [DialogueEntry],
        boardLines: [String],
        summary: SessionSummary?,
        ownership: OwnershipClaim,
        vaultPath: String,
        snapshot: ObsidianGraphSnapshot? = nil,
        writeIfMissing: Bool = true,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [BuiltInStudyNote] {
        let folderURL = courseFolderURL(for: course, vaultPath: vaultPath)
        let corePayloads = buildCoreNotePayloads(
            course: course,
            materials: materials,
            dialogue: dialogue,
            boardLines: boardLines,
            summary: summary,
            ownership: ownership,
            vaultPath: vaultPath,
            snapshot: snapshot,
            now: now,
            fileManager: fileManager
        )

        if writeIfMissing {
            let missingAnyCore = corePayloads.contains { item in
                !fileManager.fileExists(atPath: folderURL.appendingPathComponent(item.filename).path)
            }
            if missingAnyCore {
                _ = try? syncCourseToVault(
                    course: course,
                    materials: materials,
                    dialogue: dialogue,
                    boardLines: boardLines,
                    summary: summary,
                    ownership: ownership,
                    vaultPath: vaultPath,
                    now: now,
                    fileManager: fileManager
                )
            }
        }

        let urls = discoverRelevantMarkdownFiles(for: course, vaultPath: vaultPath, fileManager: fileManager)
        var notes: [BuiltInStudyNote] = []
        var seenStems = Set<String>()

        for url in urls {
            guard let content = try? String(contentsOf: url, encoding: .utf8),
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            let lowerStem = stem.lowercased()
            guard seenStems.insert(lowerStem).inserted else { continue }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
            notes.append(
                BuiltInStudyNote(
                    id: "note::\(url.path)",
                    title: stem,
                    category: classifyNoteCategory(stem: stem),
                    filePath: url.path,
                    content: content,
                    wikiLinks: extractWikiLinks(in: content),
                    backlinks: [],
                    tags: extractTags(in: content),
                    updatedAt: modified,
                    courseName: course.name
                )
            )
        }

        // Fill in any core notes purely in-memory when disk persistence is disabled
        for item in corePayloads {
            let lowerStem = item.title.lowercased()
            if !seenStems.contains(lowerStem) {
                seenStems.insert(lowerStem)
                let fallbackPath = folderURL.appendingPathComponent(item.filename).path
                notes.append(
                    BuiltInStudyNote(
                        id: "note::\(fallbackPath)",
                        title: item.title,
                        category: item.category,
                        filePath: fallbackPath,
                        content: item.content,
                        wikiLinks: extractWikiLinks(in: item.content),
                        backlinks: [],
                        tags: extractTags(in: item.content),
                        updatedAt: now,
                        courseName: course.name
                    )
                )
            }
        }

        return enrichAndSortNotes(&notes, snapshot: snapshot)
    }

    /// Loads Markdown notes across ALL courses and top-level folders in the built-in NotesVault.
    static func loadAllNotesAcrossCourses(
        courses: [SubjectCourse],
        materialsByCourse: [String: [PreparedCourseMaterial]],
        vaultPath: String,
        writeIfMissing: Bool = true,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [BuiltInStudyNote] {
        var collected: [BuiltInStudyNote] = []
        var seenIDs = Set<String>()

        for course in courses {
            let courseNotes = loadCourseNotes(
                for: course,
                materials: materialsByCourse[course.id] ?? [],
                dialogue: [],
                boardLines: [],
                summary: nil,
                ownership: course.ownership,
                vaultPath: vaultPath,
                snapshot: nil,
                writeIfMissing: writeIfMissing,
                now: now,
                fileManager: fileManager
            )
            for note in courseNotes where seenIDs.insert(note.id).inserted {
                collected.append(note)
            }
        }

        // Also include loose `.md` files directly under `<vaultPath>/` or `<vaultPath>/同桌老师/`
        let rootDirs = [
            URL(fileURLWithPath: vaultPath, isDirectory: true),
            URL(fileURLWithPath: vaultPath, isDirectory: true).appendingPathComponent("同桌老师", isDirectory: true)
        ]
        for dir in rootDirs {
            guard let items = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in items where url.pathExtension.lowercased() == "md" {
                let noteID = "note::\(url.path)"
                guard seenIDs.insert(noteID).inserted,
                      let content = try? String(contentsOf: url, encoding: .utf8),
                      !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let stem = url.deletingPathExtension().lastPathComponent
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
                collected.append(
                    BuiltInStudyNote(
                        id: noteID,
                        title: stem,
                        category: classifyNoteCategory(stem: stem),
                        filePath: url.path,
                        content: content,
                        wikiLinks: extractWikiLinks(in: content),
                        backlinks: [],
                        tags: extractTags(in: content),
                        updatedAt: modified,
                        courseName: "通用笔记"
                    )
                )
            }
        }

        return enrichAndSortNotes(&collected, snapshot: nil)
    }

    private static func enrichAndSortNotes(
        _ notes: inout [BuiltInStudyNote],
        snapshot: ObsidianGraphSnapshot?
    ) -> [BuiltInStudyNote] {
        // Pre-split lines per note once for fast contextual backlinks & unlinked mentions
        let linesPerNote = notes.map { $0.content.components(separatedBy: .newlines) }

        for i in notes.indices {
            let targetTitle = notes[i].title
            let targetLower = targetTitle.lowercased()
            var incoming: [String] = []
            var seenIncoming = Set<String>()
            var mentions: [NoteBacklinkMention] = []
            var seenMentionKeys = Set<String>()
            var unlinked: [NoteBacklinkMention] = []
            var seenUnlinkedKeys = Set<String>()

            for j in notes.indices where i != j {
                let source = notes[j]
                let pointsToTarget = source.wikiLinks.contains { raw in
                    let linkLower = raw.lowercased()
                    return linkLower == targetLower || (linkLower.count >= 2 && (targetLower.contains(linkLower) || linkLower.contains(targetLower)))
                }
                if pointsToTarget && seenIncoming.insert(source.title).inserted {
                    incoming.append(source.title)
                }

                let lines = linesPerNote[j]
                for (lineIdx, rawLine) in lines.enumerated() {
                    let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, trimmed != "---" else { continue }
                    let lineLinks = extractWikiLinks(in: rawLine)
                    let matchesLinked = lineLinks.contains { raw in
                        let lower = raw.lowercased()
                        return lower == targetLower || (lower.count >= 2 && (targetLower.contains(lower) || lower.contains(targetLower)))
                    }
                    if matchesLinked {
                        let key = "\(source.filePath)#\(lineIdx + 1)"
                        if seenMentionKeys.insert(key).inserted {
                            mentions.append(NoteBacklinkMention(
                                sourceTitle: source.title,
                                sourcePath: source.filePath,
                                lineNumber: lineIdx + 1,
                                snippet: String(trimmed.prefix(120))
                            ))
                        }
                    } else if targetTitle.count >= 2,
                              !trimmed.hasPrefix("tags:"),
                              rawLine.range(of: targetTitle, options: .caseInsensitive) != nil {
                        let key = "\(source.filePath)#\(lineIdx + 1)"
                        if seenUnlinkedKeys.insert(key).inserted && unlinked.count < 8 {
                            unlinked.append(NoteBacklinkMention(
                                sourceTitle: source.title,
                                sourcePath: source.filePath,
                                lineNumber: lineIdx + 1,
                                snippet: String(trimmed.prefix(120))
                            ))
                        }
                    }
                }
            }

            if let snapshot {
                if let gMatch = findNodeByTitleMatch(notes[i].title, in: snapshot.nodes) {
                    for b in gMatch.backlinks where b != notes[i].title && seenIncoming.insert(b).inserted {
                        incoming.append(b)
                    }
                }
                for gNode in snapshot.nodes where gNode.title != notes[i].title {
                    let points = gNode.wikiLinks.contains { raw in
                        let linkLower = raw.lowercased()
                        return linkLower == targetLower || (linkLower.count >= 2 && (targetLower.contains(linkLower) || linkLower.contains(targetLower)))
                    }
                    if points && seenIncoming.insert(gNode.title).inserted {
                        incoming.append(gNode.title)
                    }
                }
            }
            notes[i].backlinks = incoming
            notes[i].backlinkMentions = mentions
            notes[i].unlinkedMentions = unlinked
        }

        return notes.sorted { lhs, rhs in
            if lhs.category.sortPriority != rhs.category.sortPriority {
                return lhs.category.sortPriority < rhs.category.sortPriority
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.title < rhs.title
        }
    }

    @discardableResult
    static func saveBuiltInNote(
        title: String,
        content: String,
        existingFilePath: String?,
        course: SubjectCourse,
        vaultPath: String,
        writeToDisk: Bool = true,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> BuiltInStudyNote {
        let cleanTitle = sanitizeFileComponent(title)
        let folderURL = courseFolderURL(for: course, vaultPath: vaultPath)
        let targetURL: URL
        if let existingFilePath, !existingFilePath.isEmpty {
            let oldURL = URL(fileURLWithPath: existingFilePath)
            let oldStem = oldURL.deletingPathExtension().lastPathComponent
            let category = classifyNoteCategory(stem: oldStem)
            if category == .conceptCard && oldStem != cleanTitle {
                targetURL = folderURL.appendingPathComponent("\(cleanTitle).md")
                if writeToDisk && oldURL.path != targetURL.path && fileManager.fileExists(atPath: oldURL.path) {
                    try? fileManager.removeItem(at: oldURL)
                }
            } else {
                targetURL = oldURL
            }
        } else {
            targetURL = folderURL.appendingPathComponent("\(cleanTitle).md")
        }

        let resolvedStem = targetURL.deletingPathExtension().lastPathComponent
        if writeToDisk {
            try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: targetURL, atomically: true, encoding: .utf8)
        }

        return BuiltInStudyNote(
            id: "note::\(targetURL.path)",
            title: resolvedStem,
            category: classifyNoteCategory(stem: resolvedStem),
            filePath: targetURL.path,
            content: content,
            wikiLinks: extractWikiLinks(in: content),
            backlinks: [],
            tags: extractTags(in: content),
            updatedAt: now,
            courseName: course.name
        )
    }

    static func deleteBuiltInNote(
        at filePath: String,
        fileManager: FileManager = .default
    ) throws {
        guard !filePath.isEmpty, fileManager.fileExists(atPath: filePath) else { return }
        try fileManager.removeItem(atPath: filePath)
    }

    static func importMarkdownFiles(
        from sourceURLs: [URL],
        into course: SubjectCourse,
        vaultPath: String,
        writeToDisk: Bool = true,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> [BuiltInStudyNote] {
        var imported: [BuiltInStudyNote] = []
        for url in sourceURLs {
            let content = try String(contentsOf: url, encoding: .utf8)
            let stem = url.deletingPathExtension().lastPathComponent
            let note = try saveBuiltInNote(
                title: stem,
                content: content,
                existingFilePath: nil,
                course: course,
                vaultPath: vaultPath,
                writeToDisk: writeToDisk,
                now: now,
                fileManager: fileManager
            )
            imported.append(note)
        }
        return imported
    }

    /// Toggles a Markdown task checkbox (`- [ ]` <-> `- [x]`) at `lineIndex` (0-based).
    static func toggleTaskCheckbox(in markdown: String, lineIndex: Int) -> String {
        var lines = markdown.components(separatedBy: .newlines)
        guard lines.indices.contains(lineIndex) else { return markdown }
        let line = lines[lineIndex]
        if let range = line.range(of: #"- \[ \]"#, options: .regularExpression) {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [x]")
        } else if let range = line.range(of: #"- \[[xX]\]"#, options: .regularExpression) {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ]")
        }
        return lines.joined(separator: "\n")
    }

    /// Converts an unlinked plain-text mention on `lineNumber` (1-based) into `[[noteTitle]]`.
    static func wrapUnlinkedMention(in markdown: String, noteTitle: String, lineNumber: Int) -> String {
        guard !noteTitle.isEmpty else { return markdown }
        var lines = markdown.components(separatedBy: .newlines)
        let idx = lineNumber - 1
        guard lines.indices.contains(idx) else { return markdown }
        let line = lines[idx]
        if line.contains("[[\(noteTitle)]]"), lineNumber > 0 { return markdown }
        if let range = line.range(of: noteTitle, options: .caseInsensitive) {
            lines[idx] = line.replacingCharacters(in: range, with: "[[\(noteTitle)]]")
        }
        return lines.joined(separator: "\n")
    }

    static func blankNoteMarkdown(title: String, course: SubjectCourse, now: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd"
        let dateStr = fmt.string(from: now)
        let safeCourseName = sanitizeFileComponent(course.name)
        let overviewStem = "00-\(safeCourseName)-学习总览"
        let cleanTitle = cleanDisplayTitle(title)
        return """
        ---
        tags: [同桌老师, \(sanitizeFileComponent(course.category.rawValue)), 自由笔记]
        创建: \(dateStr)
        更新: \(dateStr)
        ---

        > 关联导航：[[\(overviewStem)]] · [[\(cleanDisplayTitle(course.knowledgeRoot.title))]]

        # \(cleanTitle)

        > [!tip] 核心一句话
        > 用你自己的话写清这个概念解决了什么问题，以及前提条件与代价。

        ## 要点拆解
        - 关键机制：
        - 关联双链：[[\(overviewStem)]]

        ## 待验证任务
        - [ ] 用费曼输出法向同桌老师复述一遍 [[\(cleanTitle)]]
        - [ ] 关联相关错题或对比概念
        """
    }

    static func findKnowledgeNode(matching target: String, in root: KnowledgeNode) -> KnowledgeNode? {
        let lower = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        let nodes = flattenKnowledge(root)
        if let exact = nodes.first(where: { cleanDisplayTitle($0.title).lowercased() == lower }) {
            return exact
        }
        return nodes.first(where: {
            let clean = cleanDisplayTitle($0.title).lowercased()
            return clean.count >= 2 && (clean.contains(lower) || lower.contains(clean))
        })
    }

    // MARK: - Internal Helpers

    private static func extractMarkdownSection(titled heading: String, from markdown: String) -> String? {
        guard let headingRange = markdown.range(of: heading) else { return nil }
        let afterHeading = markdown[headingRange.upperBound...]
        let body: Substring
        if let nextHeadingRange = afterHeading.range(of: "\n## ") {
            body = afterHeading[..<nextHeadingRange.lowerBound]
        } else {
            body = afterHeading
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func discoverRelevantMarkdownFiles(
        for course: SubjectCourse,
        vaultPath: String,
        fileManager: FileManager
    ) -> [URL] {
        guard !vaultPath.isEmpty else { return [] }
        let rootURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
        var candidateDirs: [URL] = [courseFolderURL(for: course, vaultPath: vaultPath)]

        let tokens = course.name
            .components(separatedBy: CharacterSet(charactersIn: " ··/\\|：:、，,；;-"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }

        if let topEntries = try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for entry in topEntries {
                let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                let name = entry.lastPathComponent
                if isDir && tokens.contains(where: { name.localizedCaseInsensitiveContains($0) || $0.localizedCaseInsensitiveContains(name) }) {
                    candidateDirs.append(entry)
                }
            }
        }

        var seenPaths = Set<String>()
        var mdFiles: [URL] = []
        for dir in candidateDirs {
            guard let level1Entries = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for entry in level1Entries {
                let values = try? entry.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
                if values?.isDirectory == true {
                    if let level2Entries = try? fileManager.contentsOfDirectory(
                        at: entry,
                        includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        for subFile in level2Entries where subFile.pathExtension.lowercased() == "md" {
                            if seenPaths.insert(subFile.path).inserted {
                                mdFiles.append(subFile)
                            }
                        }
                    }
                } else if entry.pathExtension.lowercased() == "md" {
                    if seenPaths.insert(entry.path).inserted {
                        mdFiles.append(entry)
                    }
                }
            }
        }
        return mdFiles.sorted { lhs, rhs in
            let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.lastPathComponent < rhs.lastPathComponent
        }
    }

    private static func extractNotePreview(from markdown: String, fallback: String) -> String {
        let lines = markdown.components(separatedBy: .newlines)
        var inFrontmatter = false
        for (idx, raw) in lines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if idx == 0 && trimmed == "---" {
                inFrontmatter = true
                continue
            }
            if inFrontmatter {
                if trimmed == "---" { inFrontmatter = false }
                continue
            }
            if trimmed.isEmpty || trimmed.hasPrefix("---") || trimmed.hasPrefix("> 关联") { continue }
            let clean = trimmed
                .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "^>\\s*(?:\\[![a-zA-Z]+\\]\\s*)?", with: "", options: .regularExpression)
            if clean.count >= 6 {
                return clean.count > 120 ? String(clean.prefix(118)) + "…" : clean
            }
        }
        return fallback
    }

    private static func findBestMatchingNodeID(
        for text: String,
        preferredID: String?,
        in nodes: [ObsidianGraphNode],
        fallbackID: String
    ) -> String? {
        if let preferredID, nodes.contains(where: { $0.id == preferredID }) {
            return preferredID
        }
        let lower = text.lowercased()
        let ranked = nodes
            .filter { $0.kind == .leaf || $0.kind == .branch }
            .max { lhs, rhs in
                matchScore(node: lhs, againstLowerText: lower) < matchScore(node: rhs, againstLowerText: lower)
            }
        if let best = ranked, matchScore(node: best, againstLowerText: lower) > 0 {
            return best.id
        }
        return nodes.contains(where: { $0.id == fallbackID }) ? fallbackID : nodes.first?.id
    }

    private static func matchScore(node: ObsidianGraphNode, againstLowerText lower: String) -> Int {
        var score = 0
        let tokens = MaterialPlanner.extractKeywords(from: node.title, contentExcerpt: node.excerpt)
        for tok in tokens where tok.count >= 2 && lower.contains(tok.lowercased()) {
            score += 2
        }
        if lower.contains(node.title.lowercased()) {
            score += 4
        }
        return score
    }

    private static func findNodeByTitleMatch(_ target: String, in nodes: [ObsidianGraphNode]) -> ObsidianGraphNode? {
        let lower = target.lowercased()
        if let exact = nodes.first(where: { $0.title.lowercased() == lower }) {
            return exact
        }
        return nodes.first(where: {
            let nLower = $0.title.lowercased()
            return nLower.count >= 2 && (nLower.contains(lower) || lower.contains(nLower))
        })
    }

    private static func flattenKnowledge(_ root: KnowledgeNode) -> [KnowledgeNode] {
        var out: [KnowledgeNode] = []
        var seen = Set<String>()
        func walk(_ node: KnowledgeNode) {
            guard seen.insert(node.id).inserted else { return }
            out.append(node)
            node.children.forEach(walk)
        }
        walk(root)
        return out
    }

    private static func cleanDisplayTitle(_ title: String) -> String {
        title
            .replacingOccurrences(of: "📄 ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stableHash(_ text: String) -> Int {
        var hash = 5381
        for byte in text.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return hash
    }
}

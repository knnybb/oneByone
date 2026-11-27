import AppKit
import Combine
import SwiftUI

// MARK: - Obsidian-Style Interactive Relationship Graph View (Graph-First Minimal Chrome)
//
// Design language: authentic Obsidian neutral graphite workspace (#1E1E1E / #222224 / #252528)
// paired with Obsidian amethyst accents (#A882FF / #7F6DF2), matte node clusters, directional
// arrowheads, continuous zoom label fade, floating accordion settings drawer, and learning-aware
// SRS/error-gene/prerequisite-gap overlays.

enum KnowledgeGraphDisplayMode: String, CaseIterable, Identifiable {
    case starGraph = "关系图谱"
    case treeMindmap = "树状导图"
    var id: String { rawValue }
}

fileprivate enum ObsidianGraphTheme {
    static let canvasCenter = Color(hex: 0x202023)
    static let canvasOuter = Color(hex: 0x1A1A1D)
    static let canvasBase = Color(hex: 0x1E1E1E)
    static let dotGrid = Color.white.opacity(0.03)

    static let barBg = Color(hex: 0x222224)
    static let panelBg = Color(hex: 0x252528).opacity(0.95)
    static let inputBg = Color(hex: 0x1A1A1C)
    static let elevatedPill = Color(hex: 0x2E2E32)
    static let borderHairline = Color.white.opacity(0.085)
    static let borderStrong = Color.white.opacity(0.15)
    static let frameBorder = Color(hex: 0x303036)

    static let accent = Color(hex: 0xA882FF)
    static let accentSolid = Color(hex: 0x7F6DF2)
    static let accentSoft = Color(hex: 0x7F6DF2).opacity(0.22)

    static let textPrimary = Color(hex: 0xE4E4E7)
    static let textSecondary = Color(hex: 0xA1A1AA)
    static let textMuted = Color(hex: 0x71717A)

    // Restrained, harmonious matte Obsidian node group palette
    static let root = Color(hex: 0x9E86FF)
    static let mastered = Color(hex: 0x4FA87D)
    static let needsReview = Color(hex: 0xD49B42)
    static let unlearned = Color(hex: 0x7C7C86)
    static let obsidianNote = Color(hex: 0x6E95DF)
    static let wrongQuestion = Color(hex: 0xD6686C)
    static let tag = Color(hex: 0xBA7BA6)
    static let dueAlert = Color(hex: 0xE86A6A)
    static let prereqGap = Color(hex: 0xF59E0B)
    static let searchHit = Color(hex: 0x38BDF8)
}

enum ObsidianGraphGroup: String, CaseIterable, Identifiable {
    case root = "课程主干"
    case mastered = "已掌握"
    case needsReview = "待巩固"
    case dueReview = "到期复习"
    case unlearned = "未学节点"
    case obsidianNote = "双链笔记"
    case wrongQuestion = "错题节点"
    case tag = "#标签"

    var id: String { rawValue }
    var label: String { rawValue }

    var color: Color {
        switch self {
        case .root: return ObsidianGraphTheme.root
        case .mastered: return ObsidianGraphTheme.mastered
        case .needsReview: return ObsidianGraphTheme.needsReview
        case .dueReview: return ObsidianGraphTheme.dueAlert
        case .unlearned: return ObsidianGraphTheme.unlearned
        case .obsidianNote: return ObsidianGraphTheme.obsidianNote
        case .wrongQuestion: return ObsidianGraphTheme.wrongQuestion
        case .tag: return ObsidianGraphTheme.tag
        }
    }

    func matches(_ node: ObsidianGraphNode) -> Bool {
        switch self {
        case .root:
            return node.kind == .root
        case .dueReview:
            return node.isDueForReview
        case .mastered:
            return (node.kind == .branch || node.kind == .leaf) && node.mastery == .mastered
        case .needsReview:
            return (node.kind == .branch || node.kind == .leaf) && node.mastery == .needsReview && !node.isDueForReview
        case .unlearned:
            return (node.kind == .branch || node.kind == .leaf) && node.mastery == .unlearned && !node.isDueForReview
        case .obsidianNote:
            return node.kind == .obsidianNote
        case .wrongQuestion:
            return node.kind == .wrongQuestion
        case .tag:
            return node.kind == .tag
        }
    }
}

final class InteractiveGraphController: ObservableObject {
    @Published var renderTick: Int = 0
    @Published var isSimulating: Bool = false

    let simState = GraphSimulationState()
    private var settleFramesRemaining: Int = 0
    private(set) var lastCanvasSize: CGSize = CGSize(width: 720, height: 540)

    func syncTopology(
        nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge],
        canvasSize: CGSize,
        forceReset: Bool = false
    ) {
        let validSize = CGSize(
            width: max(460, canvasSize.width),
            height: max(380, canvasSize.height)
        )
        lastCanvasSize = validSize
        if forceReset {
            simState.reset()
        }
        let seeded = GraphPhysicsEngine.seedPositions(
            for: nodes,
            edges: edges,
            canvasSize: validSize,
            preserving: forceReset ? [:] : simState.positions,
            preservingVelocities: forceReset ? [:] : simState.velocities
        )
        simState.positions = seeded.positions
        simState.velocities = seeded.velocities
        reheat(frames: forceReset ? 140 : 85)
    }

    func reheat(frames: Int = 110) {
        settleFramesRemaining = max(settleFramesRemaining, frames)
        if !isSimulating {
            isSimulating = true
        }
        renderTick &+= 1
    }

    func stepIfNeeded(
        nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge],
        canvasSize: CGSize,
        settings: GraphPhysicsSettings
    ) {
        guard isSimulating else { return }
        let validSize = CGSize(
            width: max(460, canvasSize.width),
            height: max(380, canvasSize.height)
        )
        lastCanvasSize = validSize

        if simState.positions.count != nodes.count {
            let seeded = GraphPhysicsEngine.seedPositions(
                for: nodes,
                edges: edges,
                canvasSize: validSize,
                preserving: simState.positions,
                preservingVelocities: simState.velocities
            )
            simState.positions = seeded.positions
            simState.velocities = seeded.velocities
        }

        let energy = GraphPhysicsEngine.stepSimulation(
            state: simState,
            nodes: nodes,
            edges: edges,
            canvasSize: validSize,
            settings: settings
        )
        settleFramesRemaining -= 1
        renderTick &+= 1

        if simState.pinnedNodeID == nil && (settleFramesRemaining <= 0 || (energy < 0.06 && settleFramesRemaining < 40)) {
            isSimulating = false
        }
    }
}

// MARK: - Learning-Aware Graph Helpers (Spaced Repetition, Error Genes & Prerequisite Gaps)

fileprivate struct NodeScheduleBadge {
    let label: String
    let color: Color
    let isUrgent: Bool
}

fileprivate func graphMemoryBadge(for node: ObsidianGraphNode, now: Date = Date()) -> NodeScheduleBadge? {
    if node.isDueForReview {
        return NodeScheduleBadge(label: "今日到期", color: ObsidianGraphTheme.dueAlert, isUrgent: true)
    }
    if let dueAt = node.dueAt {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: dueAt)).day ?? node.reviewIntervalDays
        if days <= 0 {
            return NodeScheduleBadge(label: "今日到期", color: ObsidianGraphTheme.dueAlert, isUrgent: true)
        }
        let intervalHint = node.reviewIntervalDays > 0 ? "（\(node.reviewIntervalDays)天间隔）" : ""
        return NodeScheduleBadge(
            label: "距下次复习 \(days) 天\(intervalHint)",
            color: days <= 1 ? ObsidianGraphTheme.prereqGap : ObsidianGraphTheme.searchHit,
            isUrgent: days <= 1
        )
    }
    if node.reviewIntervalDays > 0 {
        return NodeScheduleBadge(
            label: "复习周期 \(node.reviewIntervalDays) 天",
            color: ObsidianGraphTheme.unlearned,
            isUrgent: false
        )
    }
    return nil
}

fileprivate func isWeakOrDueNode(_ node: ObsidianGraphNode) -> Bool {
    node.isDueForReview || node.errorGeneCount > 0 || node.mastery == .needsReview || node.kind == .wrongQuestion
}

fileprivate struct PrerequisiteGapAnalysis {
    let gapEdgeIDs: Set<String>
    let gapNodeIDs: Set<String>
    let prereqsByDependentID: [String: [ObsidianGraphNode]]
}

fileprivate func computePrerequisiteGaps(
    nodes: [ObsidianGraphNode],
    edges: [ObsidianGraphEdge],
    focusNodeID: String?
) -> PrerequisiteGapAnalysis {
    let nodeMap = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
    var gapEdgeIDs: Set<String> = []
    var gapNodeIDs: Set<String> = []
    var prereqsByDependentID: [String: [ObsidianGraphNode]] = [:]

    func appendGap(for dependentID: String, prereq: ObsidianGraphNode, edgeID: String) {
        gapEdgeIDs.insert(edgeID)
        gapNodeIDs.insert(prereq.id)
        var list = prereqsByDependentID[dependentID, default: []]
        if !list.contains(where: { $0.id == prereq.id }) {
            list.append(prereq)
            prereqsByDependentID[dependentID] = list
        }
    }

    for edge in edges {
        guard let src = nodeMap[edge.sourceID], let dst = nodeMap[edge.targetID] else { continue }
        switch edge.kind {
        case .hierarchy:
            let dstNeedsFoundation = (dst.id == focusNodeID) || isWeakOrDueNode(dst) || dst.mastery != .unlearned
            if src.kind != .root && src.kind != .tag && src.mastery != .mastered && dstNeedsFoundation {
                appendGap(for: dst.id, prereq: src, edgeID: edge.id)
            }
        case .wrongLink:
            if dst.kind != .tag && dst.mastery != .mastered {
                appendGap(for: src.id, prereq: dst, edgeID: edge.id)
            }
        case .wikilink:
            if src.kind != .tag && dst.kind != .tag {
                let srcActive = (src.id == focusNodeID) || isWeakOrDueNode(src)
                let dstActive = (dst.id == focusNodeID) || isWeakOrDueNode(dst)
                if srcActive && dst.mastery != .mastered {
                    appendGap(for: src.id, prereq: dst, edgeID: edge.id)
                }
                if dstActive && src.mastery != .mastered && src.kind != .root {
                    appendGap(for: dst.id, prereq: src, edgeID: edge.id)
                }
            }
        case .tagLink:
            break
        }
    }

    return PrerequisiteGapAnalysis(
        gapEdgeIDs: gapEdgeIDs,
        gapNodeIDs: gapNodeIDs,
        prereqsByDependentID: prereqsByDependentID
    )
}

struct KnowledgeGraphView: View {
    @ObservedObject var teacher: Teacher

    @State private var displayMode: KnowledgeGraphDisplayMode = .starGraph
    @State private var scopeMode: GraphScopeMode = .courseGlobal
    @State private var localDepth: Int = 1
    @State private var edgeFilter: ObsidianEdgeFilter = .all
    @State private var searchQuery: String = ""
    @State private var settings = GraphPhysicsSettings()
    @State private var selectedGraphNodeID: String? = nil
    @State private var showOnlyDueAndWeak: Bool = false
    @State private var isCanvasExpanded: Bool = false
    @State private var highlightedGroup: ObsidianGraphGroup? = nil
    @State private var isAnimatingGrowth: Bool = false
    @State private var focusRequestToken: Int = 0

    private var root: KnowledgeNode { teacher.currentCourse.knowledgeRoot }

    private var selectedNode: KnowledgeNode {
        teacher.findNode(id: teacher.selectedNodeID, in: root) ?? root
    }

    private var activeSnapshot: ObsidianGraphSnapshot {
        scopeMode == .allCoursesGlobal ? teacher.globalGraphSnapshot : teacher.graphSnapshot
    }

    private var dueAndWeakNodeCount: Int {
        activeSnapshot.nodes.filter { isWeakOrDueNode($0) }.count
    }

    private var activeGraphNode: ObsidianGraphNode? {
        let nodes = activeSnapshot.nodes
        if let gid = selectedGraphNodeID, let found = nodes.first(where: { $0.id == gid }) {
            return found
        }
        return nodes.first(where: { $0.linkedNodeID == teacher.selectedNodeID }) ?? nodes.first
    }

    private var filteredGraph: (nodes: [ObsidianGraphNode], edges: [ObsidianGraphEdge]) {
        let base = GraphPhysicsEngine.filterSnapshot(
            activeSnapshot,
            scope: scopeMode,
            localCenterID: selectedGraphNodeID ?? activeGraphNode?.id,
            localDepth: localDepth,
            searchQuery: searchQuery,
            edgeFilter: edgeFilter,
            settings: settings
        )
        guard showOnlyDueAndWeak else { return base }

        var keepIDs: Set<String> = Set(base.nodes.filter { isWeakOrDueNode($0) }.map(\.id))
        if let focusID = selectedGraphNodeID ?? activeGraphNode?.id,
           let focusNode = base.nodes.first(where: { $0.id == focusID }),
           isWeakOrDueNode(focusNode) || !keepIDs.isEmpty {
            var expanded = keepIDs
            for edge in base.edges {
                if keepIDs.contains(edge.targetID) && edge.kind == .hierarchy {
                    expanded.insert(edge.sourceID)
                }
                if keepIDs.contains(edge.sourceID) && edge.kind == .wrongLink {
                    expanded.insert(edge.targetID)
                }
            }
            keepIDs = expanded
        }

        if !keepIDs.isEmpty, let rootNode = base.nodes.first(where: { $0.kind == .root }) {
            keepIDs.insert(rootNode.id)
        }

        let filteredNodes = base.nodes.filter { keepIDs.contains($0.id) }
        let filteredEdges = base.edges.filter { keepIDs.contains($0.sourceID) && keepIDs.contains($0.targetID) }
        return (filteredNodes, filteredEdges)
    }

    private var adaptiveMinHeight: CGFloat {
        isCanvasExpanded ? 740 : 540
    }

    var body: some View {
        let snap = activeSnapshot
        let isGraphMode = (displayMode == .starGraph)

        VStack(spacing: 0) {
            topHeaderBar(snap: snap, isDark: isGraphMode)

            Rectangle()
                .fill(isGraphMode ? ObsidianGraphTheme.borderHairline : CodexTheme.border.opacity(0.65))
                .frame(height: 1)

            switch displayMode {
            case .starGraph:
                InteractiveForceGraphCanvasView(
                    nodes: filteredGraph.nodes,
                    edges: filteredGraph.edges,
                    edgeFilter: $edgeFilter,
                    searchQuery: $searchQuery,
                    settings: $settings,
                    showOnlyDueAndWeak: $showOnlyDueAndWeak,
                    isCanvasExpanded: $isCanvasExpanded,
                    selectedNodeID: Binding(
                        get: { selectedGraphNodeID ?? activeGraphNode?.id },
                        set: { newID in
                            selectedGraphNodeID = newID
                            if let newID,
                               let gNode = activeSnapshot.nodes.first(where: { $0.id == newID }),
                               let linked = gNode.linkedNodeID {
                                teacher.selectedNodeID = linked
                            }
                        }
                    ),
                    highlightedGroup: $highlightedGroup,
                    isAnimatingGrowth: $isAnimatingGrowth,
                    focusRequestToken: focusRequestToken,
                    onDoubleClickNode: { gNode in
                        openNoteForGraphNode(gNode)
                    },
                    onSyncNotes: {
                        _ = teacher.syncToObsidianVault(silent: false)
                    },
                    onRefresh: {
                        teacher.refreshObsidianGraph()
                        if scopeMode == .allCoursesGlobal {
                            teacher.refreshGlobalVaultData()
                        }
                    }
                )
                .frame(minHeight: 420, maxHeight: .infinity)

            case .treeMindmap:
                treeMindmapBody
            }

            Rectangle()
                .fill(isGraphMode ? ObsidianGraphTheme.borderHairline : CodexTheme.border.opacity(0.65))
                .frame(height: 1)

            compactInspectorBar(snap: snap, isDark: isGraphMode)
        }
        .frame(minHeight: adaptiveMinHeight, maxHeight: .infinity)
        .background(isGraphMode ? ObsidianGraphTheme.canvasBase : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isGraphMode ? ObsidianGraphTheme.frameBorder : CodexTheme.border, lineWidth: 1)
        )
        .onAppear {
            teacher.refreshObsidianGraph()
            if selectedGraphNodeID == nil {
                selectedGraphNodeID = teacher.graphSnapshot.nodes.first(where: { $0.linkedNodeID == teacher.selectedNodeID })?.id
                    ?? teacher.graphSnapshot.nodes.first?.id
            }
        }
    }

    // MARK: - Single Slim Header Bar (Obsidian Dark in Graph Mode, Clean Light in Tree Mode)

    private func topHeaderBar(snap: ObsidianGraphSnapshot, isDark: Bool) -> some View {
        HStack(spacing: 8) {
            // View mode switch (Graph vs Tree)
            HStack(spacing: 2) {
                ForEach(KnowledgeGraphDisplayMode.allCases) { mode in
                    let isSelected = displayMode == mode
                    Button(action: { displayMode = mode }) {
                        HStack(spacing: 4) {
                            Image(systemName: mode == .starGraph ? "point.3.connected.trianglepath.dotted" : "list.bullet.indent")
                                .font(.system(size: 10, weight: .semibold))
                            Text(mode.rawValue)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        }
                        .foregroundStyle(
                            isDark
                            ? (isSelected ? ObsidianGraphTheme.textPrimary : ObsidianGraphTheme.textSecondary)
                            : (isSelected ? CodexTheme.textPrimary : CodexTheme.textSecondary)
                        )
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isSelected ? (isDark ? ObsidianGraphTheme.elevatedPill : Color.white) : Color.clear)
                        )
                        .shadow(color: Color.black.opacity(!isDark && isSelected ? 0.06 : 0), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isDark ? ObsidianGraphTheme.inputBg : CodexTheme.controlBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isDark ? ObsidianGraphTheme.borderHairline : Color.clear, lineWidth: 1)
            )

            if displayMode == .starGraph {
                // Scope switch
                HStack(spacing: 2) {
                    scopePill(.courseGlobal, title: "本课", isDark: isDark)
                    scopePill(.localNeighborhood, title: "局部", isDark: isDark)
                    scopePill(.allCoursesGlobal, title: "全库", isDark: isDark)
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isDark ? ObsidianGraphTheme.inputBg : CodexTheme.controlBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isDark ? ObsidianGraphTheme.borderHairline : Color.clear, lineWidth: 1)
                )

                if scopeMode == .localNeighborhood {
                    HStack(spacing: 2) {
                        ForEach([1, 2], id: \.self) { hop in
                            Button(action: { localDepth = hop }) {
                                Text("\(hop)跳")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(localDepth == hop ? Color.white : ObsidianGraphTheme.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(localDepth == hop ? ObsidianGraphTheme.accentSolid : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 7).fill(ObsidianGraphTheme.accentSoft))
                }

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showOnlyDueAndWeak.toggle()
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: showOnlyDueAndWeak ? "flame.fill" : "clock.badge.exclamationmark")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(dueAndWeakNodeCount > 0 ? "到期与薄弱 (\(dueAndWeakNodeCount))" : "到期与薄弱")
                            .font(.system(size: 11, weight: showOnlyDueAndWeak ? .semibold : .medium))
                    }
                    .foregroundStyle(
                        showOnlyDueAndWeak
                        ? .white
                        : (dueAndWeakNodeCount > 0 ? Color(hex: 0xFCA5A5) : ObsidianGraphTheme.textSecondary)
                    )
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(
                            showOnlyDueAndWeak
                            ? ObsidianGraphTheme.dueAlert
                            : (dueAndWeakNodeCount > 0 ? ObsidianGraphTheme.dueAlert.opacity(0.16) : ObsidianGraphTheme.inputBg)
                        )
                    )
                    .overlay(
                        Capsule().stroke(
                            showOnlyDueAndWeak
                            ? Color.clear
                            : (dueAndWeakNodeCount > 0 ? ObsidianGraphTheme.dueAlert.opacity(0.45) : ObsidianGraphTheme.borderHairline),
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
                .help("开启学习聚焦模式：只显示到期复习、薄弱待巩固与高频错因节点及其前置依赖")
            }

            Spacer(minLength: 8)

            Text("\(filteredGraph.nodes.count) 节点 · \(filteredGraph.edges.count) 连线 · \(snap.scannedMarkdownCount) .md")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(isDark ? ObsidianGraphTheme.textMuted : CodexTheme.textTertiary)
                .lineLimit(1)

            if displayMode == .starGraph {
                Button(action: {
                    isAnimatingGrowth.toggle()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: isAnimatingGrowth ? "stop.fill" : "play.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(isAnimatingGrowth ? "停止" : "生长")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(isAnimatingGrowth ? Color.white : ObsidianGraphTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule().fill(isAnimatingGrowth ? ObsidianGraphTheme.accentSolid : ObsidianGraphTheme.accentSoft)
                    )
                    .overlay(
                        Capsule().stroke(ObsidianGraphTheme.accent.opacity(0.35), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .help("Obsidian 知识生长回放（Animate）")
            }

            Menu {
                Button("把本节课堂写入 Markdown 笔记") { _ = teacher.syncToObsidianVault(silent: false) }
                Button("刷新关系图谱") {
                    teacher.refreshObsidianGraph()
                    if scopeMode == .allCoursesGlobal { teacher.refreshGlobalVaultData() }
                }
                Divider()
                Button("打开 Markdown 笔记工作区") {
                    teacher.openBuiltInNoteWorkbench(preferCategory: .dailyReview)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDark ? ObsidianGraphTheme.textSecondary : CodexTheme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(isDark ? ObsidianGraphTheme.barBg : Color(hex: 0xF8FAFC))
    }

    private func scopePill(_ mode: GraphScopeMode, title: String, isDark: Bool) -> some View {
        let active = scopeMode == mode
        return Button(action: {
            scopeMode = mode
            if mode == .allCoursesGlobal {
                teacher.refreshGlobalVaultData()
            }
        }) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : (isDark ? ObsidianGraphTheme.textSecondary : CodexTheme.textSecondary))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? ObsidianGraphTheme.accentSolid : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Compact Bottom Inspector Strip

    @ViewBuilder
    private func compactInspectorBar(snap: ObsidianGraphSnapshot, isDark: Bool) -> some View {
        let gNode = activeGraphNode
        let linkedKnowledge = gNode?.linkedNodeID.flatMap { teacher.findNode(id: $0, in: root) }
        let matchedWrong = gNode?.wrongQuestionID.flatMap { wid in
            teacher.currentCourse.wrongQuestions.first(where: { $0.id == wid })
        }
        let memoryBadge = gNode.flatMap { graphMemoryBadge(for: $0) }
        let gapAnalysis = computePrerequisiteGaps(
            nodes: snap.nodes,
            edges: snap.edges,
            focusNodeID: gNode?.id
        )
        let prereqGaps = gNode.flatMap { gapAnalysis.prereqsByDependentID[$0.id] } ?? []
        let dotColor = gNode.map(graphBadgeColor) ?? masteryColor(selectedNode.mastery)
        let isUnresolvedStub = (gNode?.kind == .obsidianNote && gNode?.filePath == nil)

        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(isUnresolvedStub ? ObsidianGraphTheme.canvasBase : dotColor)
                    .frame(width: 9, height: 9)
                    .overlay(
                        Circle()
                            .stroke(dotColor, style: StrokeStyle(lineWidth: 1.3, dash: isUnresolvedStub ? [2, 1.5] : []))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(gNode?.title ?? selectedNode.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(isDark ? ObsidianGraphTheme.textPrimary : CodexTheme.textPrimary)
                            .lineLimit(1)

                        Text(gNode.map(graphBadgeText) ?? selectedNode.mastery.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(dotColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(dotColor.opacity(isDark ? 0.18 : 0.12)))

                        if let memoryBadge {
                            HStack(spacing: 3) {
                                Image(systemName: memoryBadge.isUrgent ? "alarm.fill" : "calendar.badge.clock")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(memoryBadge.label)
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(
                                isDark
                                ? (memoryBadge.isUrgent ? Color(hex: 0xFCA5A5) : Color(hex: 0x7DD3FC))
                                : (memoryBadge.isUrgent ? Color(hex: 0xB91C1C) : Color(hex: 0x0369A1))
                            )
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(memoryBadge.color.opacity(isDark ? 0.20 : (memoryBadge.isUrgent ? 0.16 : 0.12))))
                        }

                        if let gNode, gNode.errorGeneCount > 0 {
                            let summaryText = gNode.errorGeneSummary.isEmpty ? "高频卡壳" : gNode.errorGeneSummary
                            HStack(spacing: 3) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9))
                                Text("错因：\(summaryText) ×\(gNode.errorGeneCount)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isDark ? Color(hex: 0xFDBA74) : Color(hex: 0xC2410C))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: 0xF97316).opacity(isDark ? 0.20 : 0.14)))
                        }
                    }

                    if !prereqGaps.isEmpty {
                        HStack(spacing: 5) {
                            Text("前置缺口：")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(isDark ? Color(hex: 0xFCD34D) : Color(hex: 0xB45309))
                            ForEach(prereqGaps.prefix(2)) { gap in
                                Button(action: {
                                    selectedGraphNodeID = gap.id
                                    if let linked = gap.linkedNodeID {
                                        teacher.selectedNodeID = linked
                                    }
                                    focusRequestToken &+= 1
                                }) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "arrow.uturn.backward.circle.fill")
                                            .font(.system(size: 9.5))
                                        Text("\(gap.title)（\(gap.mastery.rawValue)）")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(isDark ? Color(hex: 0xFDE68A) : Color(hex: 0x92400E))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(isDark ? ObsidianGraphTheme.prereqGap.opacity(0.18) : Color(hex: 0xFEF3C7)))
                                    .overlay(Capsule().stroke(ObsidianGraphTheme.prereqGap.opacity(0.55), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                                .help("点击跳转并定位前置薄弱节点「\(gap.title)」")
                            }
                        }
                    } else {
                        Text((gNode?.excerpt.isEmpty == false ? gNode?.excerpt : selectedNode.summary) ?? "")
                            .font(.system(size: 11.5))
                            .foregroundStyle(isDark ? ObsidianGraphTheme.textSecondary : CodexTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 10)

            if let wq = matchedWrong {
                Button(action: { teacher.quizWrongQuestion(wq) }) {
                    Label("抽查错题", systemImage: "mic.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(ObsidianGraphTheme.wrongQuestion))
                }
                .buttonStyle(.plain)

                if !wq.dismissed {
                    Button(action: { teacher.dismissWrongQuestion(wq) }) {
                        Text("移出队列")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isDark ? ObsidianGraphTheme.textSecondary : CodexTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(isDark ? ObsidianGraphTheme.elevatedPill : CodexTheme.controlBg))
                    }
                    .buttonStyle(.plain)
                }
            } else if let gNode, gNode.kind == .tag {
                Button(action: {
                    searchQuery = gNode.tags.first ?? ""
                }) {
                    Label("按 #\(gNode.tags.first ?? "") 过滤", systemImage: "tag")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isDark ? ObsidianGraphTheme.accent : CodexTheme.violet)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(isDark ? ObsidianGraphTheme.accentSoft : CodexTheme.violetSoft))
                }
                .buttonStyle(.plain)
            } else {
                let targetNode = linkedKnowledge ?? selectedNode

                if displayMode == .starGraph, let gNode {
                    Button(action: {
                        selectedGraphNodeID = gNode.id
                        if scopeMode == .localNeighborhood {
                            scopeMode = .courseGlobal
                        } else {
                            scopeMode = .localNeighborhood
                            localDepth = 1
                        }
                        focusRequestToken &+= 1
                    }) {
                        Image(systemName: scopeMode == .localNeighborhood ? "circle.grid.cross.fill" : "scope")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(scopeMode == .localNeighborhood ? ObsidianGraphTheme.accent : ObsidianGraphTheme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle().fill(scopeMode == .localNeighborhood ? ObsidianGraphTheme.accentSoft : ObsidianGraphTheme.elevatedPill)
                            )
                            .overlay(
                                Circle().stroke(
                                    scopeMode == .localNeighborhood ? ObsidianGraphTheme.accent.opacity(0.45) : ObsidianGraphTheme.borderHairline,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help(scopeMode == .localNeighborhood ? "退出局部图谱并恢复全局" : "聚焦此节点的 1 跳局部关系图")
                }

                Button(action: { teacher.explainKnowledgeNode(targetNode) }) {
                    Label("讲解", systemImage: "speaker.wave.2")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isDark ? ObsidianGraphTheme.textPrimary : CodexTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(isDark ? ObsidianGraphTheme.elevatedPill : CodexTheme.controlBg))
                        .overlay(
                            Capsule().stroke(
                                isDark ? ObsidianGraphTheme.borderStrong : CodexTheme.controlBorder.opacity(0.65),
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)

                Button(action: { openNoteForGraphNode(gNode) }) {
                    Label("打开笔记", systemImage: "doc.text")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(isDark ? ObsidianGraphTheme.accentSolid : CodexTheme.accent))
                }
                .buttonStyle(.plain)

                Menu {
                    Button("🎯 语音抽查该节点") { teacher.quizKnowledgeNode(targetNode) }
                    Button("切换掌握度（当前：\(targetNode.mastery.rawValue)）") { teacher.cycleNodeMastery(nodeID: targetNode.id) }
                    Button("聚焦此节点的 1 跳局部图谱") {
                        if let gNode { selectedGraphNodeID = gNode.id }
                        scopeMode = .localNeighborhood
                        localDepth = 1
                        focusRequestToken &+= 1
                    }
                    Button("写入今日复盘笔记") { teacher.appendNodeToObsidianDailyNote(targetNode) }

                    if let gNode, !gNode.wikiLinks.isEmpty {
                        Menu("出链 (\(gNode.wikiLinks.count))") {
                            ForEach(gNode.wikiLinks, id: \.self) { linkTitle in
                                Button("[[\(linkTitle)]]") { jumpToGraphTitle(linkTitle, in: snap) }
                            }
                        }
                    }
                    if let gNode, !gNode.backlinks.isEmpty {
                        Menu("反向链接 (\(gNode.backlinks.count))") {
                            ForEach(gNode.backlinks, id: \.self) { srcTitle in
                                Button("← [[\(srcTitle)]]") { jumpToGraphTitle(srcTitle, in: snap) }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isDark ? ObsidianGraphTheme.textSecondary : CodexTheme.textSecondary)
                        .frame(width: 26, height: 26)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多操作与双向链接列表")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(isDark ? ObsidianGraphTheme.barBg : Color.white)
    }

    // MARK: - Tree Mindmap Alternative View

    private var treeMindmapBody: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            HStack(alignment: .center, spacing: 26) {
                MindmapNodeCard(
                    node: root,
                    isRoot: true,
                    isSelected: selectedNode.id == root.id,
                    isRecentlyLit: teacher.recentlyLitNodeIDs.contains(root.id),
                    onSelect: { selectKnowledgeNode(root) },
                    onSpeak: { teacher.explainKnowledgeNode(root) },
                    onQuiz: { teacher.quizKnowledgeNode(root) }
                )
                .frame(width: 240)

                VStack(alignment: .leading, spacing: 18) {
                    ForEach(root.children) { branch in
                        HStack(alignment: .center, spacing: 18) {
                            HStack(spacing: 0) {
                                Rectangle().fill(CodexTheme.border).frame(width: 20, height: 1.5)
                                Circle().fill(CodexTheme.accent).frame(width: 6, height: 6)
                            }

                            MindmapNodeCard(
                                node: branch,
                                isRoot: false,
                                isSelected: selectedNode.id == branch.id,
                                isRecentlyLit: teacher.recentlyLitNodeIDs.contains(branch.id),
                                onSelect: { selectKnowledgeNode(branch) },
                                onSpeak: { teacher.explainKnowledgeNode(branch) },
                                onQuiz: { teacher.quizKnowledgeNode(branch) }
                            )
                            .frame(width: 230)

                            if !branch.children.isEmpty {
                                HStack(spacing: 0) {
                                    Circle().fill(CodexTheme.blue).frame(width: 5, height: 5)
                                    Rectangle().fill(CodexTheme.border).frame(width: 18, height: 1.5)
                                }

                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(branch.children) { leaf in
                                        MindmapNodeCard(
                                            node: leaf,
                                            isRoot: false,
                                            isSelected: selectedNode.id == leaf.id,
                                            isRecentlyLit: teacher.recentlyLitNodeIDs.contains(leaf.id),
                                            onSelect: { selectKnowledgeNode(leaf) },
                                            onSpeak: { teacher.explainKnowledgeNode(leaf) },
                                            onQuiz: { teacher.quizKnowledgeNode(leaf) }
                                        )
                                        .frame(width: 220)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
        .frame(minHeight: 420, maxHeight: .infinity)
        .background(Color(hex: 0xF8FAFC))
    }

    // MARK: - Navigation Helpers

    private func openNoteForGraphNode(_ gNode: ObsidianGraphNode?) {
        let linked = gNode?.linkedNodeID.flatMap { teacher.findNode(id: $0, in: root) }
        teacher.openNodeInBuiltInNotes(graphNode: gNode, knowledgeNode: linked)
    }

    private func selectKnowledgeNode(_ node: KnowledgeNode) {
        teacher.selectedNodeID = node.id
        if let g = activeSnapshot.nodes.first(where: { $0.linkedNodeID == node.id }) {
            selectedGraphNodeID = g.id
        }
    }

    private func jumpToGraphTitle(_ title: String, in snap: ObsidianGraphSnapshot) {
        let lower = title.lowercased()
        if let hit = snap.nodes.first(where: { $0.title.lowercased() == lower })
            ?? snap.nodes.first(where: { $0.title.lowercased().contains(lower) || lower.contains($0.title.lowercased()) }) {
            selectedGraphNodeID = hit.id
            if let linked = hit.linkedNodeID {
                teacher.selectedNodeID = linked
            }
            focusRequestToken &+= 1
        } else {
            teacher.toast("当前图谱范围内暂未匹配到 [[\(title)]]")
        }
    }

    private func graphBadgeText(for node: ObsidianGraphNode) -> String {
        switch node.kind {
        case .obsidianNote: return node.filePath == nil ? "待建虚链" : "Markdown 笔记"
        case .wrongQuestion: return "R4 错题"
        case .tag: return "#标签"
        case .root, .branch, .leaf: return node.mastery.rawValue
        }
    }

    private func graphBadgeColor(for node: ObsidianGraphNode) -> Color {
        switch node.kind {
        case .obsidianNote: return node.filePath == nil ? ObsidianGraphTheme.unlearned : ObsidianGraphTheme.obsidianNote
        case .wrongQuestion: return ObsidianGraphTheme.wrongQuestion
        case .tag: return ObsidianGraphTheme.tag
        case .root: return ObsidianGraphTheme.root
        case .branch, .leaf: return masteryColor(node.mastery)
        }
    }

    private func masteryColor(_ state: MasteryState) -> Color {
        switch state {
        case .mastered: return ObsidianGraphTheme.mastered
        case .needsReview: return ObsidianGraphTheme.needsReview
        case .unlearned: return ObsidianGraphTheme.unlearned
        }
    }
}

// MARK: - Live Spring-Physics Interactive Graph Canvas (Obsidian Style)

struct InteractiveForceGraphCanvasView: View {
    let nodes: [ObsidianGraphNode]
    let edges: [ObsidianGraphEdge]
    @Binding var edgeFilter: ObsidianEdgeFilter
    @Binding var searchQuery: String
    @Binding var settings: GraphPhysicsSettings
    @Binding var showOnlyDueAndWeak: Bool
    @Binding var isCanvasExpanded: Bool
    @Binding var selectedNodeID: String?
    @Binding var highlightedGroup: ObsidianGraphGroup?
    @Binding var isAnimatingGrowth: Bool
    let focusRequestToken: Int
    let onDoubleClickNode: (ObsidianGraphNode) -> Void
    let onSyncNotes: () -> Void
    let onRefresh: () -> Void

    @StateObject private var controller = InteractiveGraphController()
    @State private var canvasSize: CGSize = CGSize(width: 720, height: 540)
    @State private var hoveredNodeID: String? = nil
    @State private var showControlsPanel: Bool = false

    // Obsidian settings accordion sections
    @State private var sectionFiltersOpen: Bool = true
    @State private var sectionGroupsOpen: Bool = true
    @State private var sectionDisplayOpen: Bool = false
    @State private var sectionForcesOpen: Bool = false

    // Camera & gesture state
    @State private var zoom: CGFloat = 1.0
    @State private var gestureZoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var gesturePanStart: CGSize? = nil
    @State private var draggingNodeID: String? = nil

    // Wheel zoom tracking
    @State private var isCanvasHovered: Bool = false
    @State private var isDrawerHovered: Bool = false
    @State private var lastHoverPoint: CGPoint? = nil
    @State private var scrollMonitor: Any? = nil

    // Time-lapse growth playback ("Animate")
    @State private var growthOrder: [String] = []
    @State private var growthRevealProgress: Double = 1.0
    @State private var growthStartDate: Date? = nil

    private var activeFocusID: String? {
        hoveredNodeID ?? selectedNodeID
    }

    private var hasDueNodes: Bool {
        nodes.contains(where: \.isDueForReview)
    }

    private var neighborSet: Set<String> {
        guard let fid = activeFocusID else { return [] }
        var out: Set<String> = [fid]
        for edge in edges {
            if edge.sourceID == fid { out.insert(edge.targetID) }
            if edge.targetID == fid { out.insert(edge.sourceID) }
        }
        return out
    }

    private var groupMatchedIDs: Set<String> {
        guard let group = highlightedGroup else { return [] }
        return Set(nodes.filter { group.matches($0) }.map(\.id))
    }

    private var directSearchHitIDs: Set<String> {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return Set(
            nodes.filter {
                $0.title.lowercased().contains(q)
                    || $0.excerpt.lowercased().contains(q)
                    || $0.tags.contains(where: { $0.lowercased().contains(q) })
            }.map(\.id)
        )
    }

    private var effectiveZoom: CGFloat {
        min(2.6, max(0.45, zoom * gestureZoom))
    }

    private var hoveredNode: ObsidianGraphNode? {
        guard let hid = hoveredNodeID else { return nil }
        return nodes.first(where: { $0.id == hid })
    }

    private var topologySignature: String {
        let nodeSig = nodes.map(\.id).joined(separator: ",")
        return "\(nodes.count)-\(edges.count)-\(nodeSig.hashValue)"
    }

    private var groupCounts: [(group: ObsidianGraphGroup, count: Int)] {
        ObsidianGraphGroup.allCases.compactMap { group in
            let count = nodes.filter { group.matches($0) }.count
            return count > 0 ? (group, count) : nil
        }
    }

    var body: some View {
        GeometryReader { geo in
            let _ = controller.renderTick
            ZStack(alignment: .topTrailing) {
                RadialGradient(
                    colors: [ObsidianGraphTheme.canvasCenter, ObsidianGraphTheme.canvasOuter],
                    center: .center,
                    startRadius: 24,
                    endRadius: max(geo.size.width, geo.size.height) * 0.80
                )

                TimelineView(
                    .animation(
                        minimumInterval: (controller.isSimulating || isAnimatingGrowth) ? (1.0 / 60.0) : (1.0 / 24.0),
                        paused: !(controller.isSimulating || hasDueNodes || isAnimatingGrowth)
                    )
                ) { timeline in
                    let pulsePhase = CGFloat(0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 3.2))
                    Canvas { ctx, size in
                        renderGraph(ctx: &ctx, size: size, pulsePhase: pulsePhase)
                    }
                    .onChange(of: timeline.date) { date in
                        controller.stepIfNeeded(
                            nodes: nodes,
                            edges: edges,
                            canvasSize: geo.size,
                            settings: settings
                        )
                        if isAnimatingGrowth {
                            let start = growthStartDate ?? date
                            let progress = min(1.0, max(0.0, date.timeIntervalSince(start) / 2.2))
                            growthRevealProgress = progress
                            if progress >= 1.0 {
                                isAnimatingGrowth = false
                                growthRevealProgress = 1.0
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        isCanvasHovered = true
                        lastHoverPoint = pt
                        if draggingNodeID == nil && !isDrawerHovered {
                            hoveredNodeID = hitTestNode(at: pt, size: geo.size)?.id
                        }
                    case .ended:
                        isCanvasHovered = false
                        if draggingNodeID == nil {
                            hoveredNodeID = nil
                        }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if draggingNodeID == nil && gesturePanStart == nil {
                                if let hit = hitTestNode(at: value.startLocation, size: geo.size) {
                                    draggingNodeID = hit.id
                                    selectedNodeID = hit.id
                                    controller.simState.pinnedNodeID = hit.id
                                    controller.reheat(frames: 140)
                                } else {
                                    gesturePanStart = pan
                                }
                            }

                            if let dragID = draggingNodeID {
                                let worldPt = viewToWorld(value.location, size: geo.size)
                                controller.simState.positions[dragID] = CGPoint(
                                    x: min(max(24, worldPt.x), geo.size.width - 24),
                                    y: min(max(24, worldPt.y), geo.size.height - 24)
                                )
                                controller.simState.velocities[dragID] = .zero
                                controller.reheat(frames: 90)
                            } else if let basePan = gesturePanStart {
                                pan = CGSize(
                                    width: basePan.width + value.translation.width,
                                    height: basePan.height + value.translation.height
                                )
                            }
                        }
                        .onEnded { value in
                            let movedDist = hypot(value.translation.width, value.translation.height)
                            if movedDist < 4.5 {
                                if let hit = hitTestNode(at: value.location, size: geo.size) {
                                    selectedNodeID = hit.id
                                } else if highlightedGroup != nil {
                                    highlightedGroup = nil
                                }
                            }
                            controller.simState.pinnedNodeID = nil
                            draggingNodeID = nil
                            gesturePanStart = nil
                            controller.reheat(frames: 80)
                        }
                )
                .simultaneousGesture(
                    SpatialTapGesture(count: 2)
                        .onEnded { event in
                            if let hit = hitTestNode(at: event.location, size: geo.size) {
                                selectedNodeID = hit.id
                                onDoubleClickNode(hit)
                            }
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { value in gestureZoom = value }
                        .onEnded { value in
                            zoom = min(2.6, max(0.45, zoom * value))
                            gestureZoom = 1.0
                        }
                )

                // Empty state for weak/due filter
                if showOnlyDueAndWeak && nodes.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(ObsidianGraphTheme.mastered)
                        Text("当前没有到期复习或高频薄弱节点")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(ObsidianGraphTheme.textPrimary)
                        Text("记忆曲线保持良好，可以切换回全量图谱继续探索前置知识")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ObsidianGraphTheme.textSecondary)
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                showOnlyDueAndWeak = false
                            }
                        }) {
                            Text("显示全部节点")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(ObsidianGraphTheme.accentSolid))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Top-left active filter / group / growth chips
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if let group = highlightedGroup {
                            floatingFilterChip(
                                title: "高亮分组：\(group.label)",
                                dotColor: group.color
                            ) {
                                highlightedGroup = nil
                            }
                        }
                        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            floatingFilterChip(
                                title: "搜索：\(searchQuery)",
                                dotColor: ObsidianGraphTheme.searchHit
                            ) {
                                searchQuery = ""
                            }
                        }
                        if edgeFilter != .all {
                            floatingFilterChip(
                                title: "连线：\(edgeFilter.rawValue)",
                                dotColor: ObsidianGraphTheme.accent
                            ) {
                                edgeFilter = .all
                            }
                        }
                        if isAnimatingGrowth {
                            floatingFilterChip(
                                title: "知识生长回放 \(Int(growthRevealProgress * 100))%",
                                dotColor: ObsidianGraphTheme.accent
                            ) {
                                isAnimatingGrowth = false
                                growthRevealProgress = 1.0
                            }
                        }
                        Spacer()
                    }
                    Spacer()
                }
                .padding(12)
                .allowsHitTesting(highlightedGroup != nil || !searchQuery.isEmpty || edgeFilter != .all || isAnimatingGrowth)

                // Top-right Obsidian Settings Gear or Collapsible Accordion Drawer
                if showControlsPanel {
                    graphControlsDrawer
                        .frame(width: 268)
                        .frame(maxHeight: max(280, geo.size.height - 76))
                        .padding(12)
                        .onHover { inside in
                            isDrawerHovered = inside
                        }
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.16)) { showControlsPanel = true }
                    }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ObsidianGraphTheme.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(ObsidianGraphTheme.panelBg))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(ObsidianGraphTheme.borderHairline, lineWidth: 1))
                            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                    .help("打开 Obsidian 图谱设置面板（筛选 · 分组 · 显示 · 力学）")
                    .padding(12)
                }

                // Bottom floating Hover Preview (left) & Interactive Legend + Zoom/Fit HUD (right)
                VStack {
                    Spacer()
                    HStack(alignment: .bottom, spacing: 10) {
                        if let hoveredNode {
                            hoverPreviewCard(for: hoveredNode)
                                .allowsHitTesting(false)
                        }

                        Spacer(minLength: 8)

                        VStack(alignment: .trailing, spacing: 6) {
                            interactiveLegendStrip
                            zoomAndFitBar
                        }
                    }
                    .padding(12)
                }
            }
            .onAppear {
                canvasSize = geo.size
                controller.syncTopology(nodes: nodes, edges: edges, canvasSize: geo.size, forceReset: true)
                installScrollMonitorIfNeeded(canvasSizeProvider: { canvasSize })
            }
            .onDisappear {
                removeScrollMonitor()
            }
            .onChange(of: topologySignature) { _ in
                canvasSize = geo.size
                controller.syncTopology(nodes: nodes, edges: edges, canvasSize: geo.size, forceReset: false)
                if isAnimatingGrowth {
                    growthOrder = GraphPhysicsEngine.buildGrowthOrder(nodes: nodes, edges: edges)
                }
            }
            .onChange(of: geo.size) { newSize in
                canvasSize = newSize
            }
            .onChange(of: isAnimatingGrowth) { animating in
                if animating {
                    growthOrder = GraphPhysicsEngine.buildGrowthOrder(nodes: nodes, edges: edges)
                    growthStartDate = Date()
                    growthRevealProgress = 0.0
                    controller.reheat(frames: 150)
                } else {
                    growthRevealProgress = 1.0
                }
            }
            .onChange(of: focusRequestToken) { _ in
                focusOnSelectedNode(size: geo.size)
            }
        }
    }

    // MARK: - Top-Left Active Filter Chip

    private func floatingFilterChip(title: String, dotColor: Color, onClear: @escaping () -> Void) -> some View {
        Button(action: onClear) {
            HStack(spacing: 5) {
                Circle().fill(dotColor).frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ObsidianGraphTheme.textPrimary)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(ObsidianGraphTheme.textMuted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(ObsidianGraphTheme.panelBg))
            .overlay(Capsule().stroke(ObsidianGraphTheme.borderHairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom-Left Obsidian Hover Preview Card

    private func hoverPreviewCard(for node: ObsidianGraphNode) -> some View {
        let mem = graphMemoryBadge(for: node)
        let gapCount = computePrerequisiteGaps(
            nodes: nodes,
            edges: edges,
            focusNodeID: node.id
        ).prereqsByDependentID[node.id]?.count ?? 0
        let accentCol = nodeColor(for: node)

        return HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accentCol)
                .frame(width: 3, height: 34)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(node.title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ObsidianGraphTheme.textPrimary)
                        .lineLimit(1)

                    if let mem {
                        Text(mem.label)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(mem.isUrgent ? Color(hex: 0xFCA5A5) : Color(hex: 0x7DD3FC))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(mem.color.opacity(0.20)))
                    }
                }

                if !node.excerpt.isEmpty {
                    Text(node.excerpt)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ObsidianGraphTheme.textSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: 260, alignment: .leading)
                }

                HStack(spacing: 8) {
                    if node.errorGeneCount > 0 {
                        let gene = node.errorGeneSummary.isEmpty ? "高频卡壳" : node.errorGeneSummary
                        Text("错因：\(gene) ×\(node.errorGeneCount)")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color(hex: 0xFDBA74))
                    }
                    if gapCount > 0 {
                        Text("前置缺口：\(gapCount) 处")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color(hex: 0xFCD34D))
                    }
                    Text("出链 \(node.wikiLinks.count) · 反链 \(node.backlinks.count) · 双击打开")
                        .font(.system(size: 9.5))
                        .foregroundStyle(ObsidianGraphTheme.textMuted)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(ObsidianGraphTheme.panelBg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(accentCol.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.32), radius: 10, y: 4)
    }

    // MARK: - Bottom-Right Interactive Legend & Zoom / Fit Bar

    private var interactiveLegendStrip: some View {
        HStack(spacing: 6) {
            ForEach(groupCounts, id: \.group.id) { entry in
                let isSelected = highlightedGroup == entry.group
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        highlightedGroup = isSelected ? nil : entry.group
                    }
                }) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(entry.group.color)
                            .frame(width: 6, height: 6)
                        Text(entry.group.label)
                            .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? ObsidianGraphTheme.textPrimary : ObsidianGraphTheme.textSecondary)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isSelected ? entry.group.color.opacity(0.22) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .help("点击高亮「\(entry.group.label)」分组 (\(entry.count))")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(ObsidianGraphTheme.panelBg))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ObsidianGraphTheme.borderHairline, lineWidth: 1))
    }

    private var zoomAndFitBar: some View {
        HStack(spacing: 5) {
            Button(action: {
                withAnimation(.easeOut(duration: 0.15)) {
                    zoom = max(0.45, zoom - 0.16)
                }
            }) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("缩小")

            Text("\(Int(effectiveZoom * 100))%")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .frame(minWidth: 36)

            Button(action: {
                withAnimation(.easeOut(duration: 0.15)) {
                    zoom = min(2.6, zoom + 0.16)
                }
            }) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("放大")

            Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(width: 1, height: 12)

            Button(action: {
                fitToView()
            }) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("自适应缩放并居中全部节点 (Fit to View)")

            Button(action: {
                withAnimation(.easeOut(duration: 0.2)) {
                    zoom = 1.0
                    pan = .zero
                }
                controller.syncTopology(nodes: nodes, edges: edges, canvasSize: canvasSize, forceReset: true)
            }) {
                Image(systemName: "dot.scope")
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("重置力场与居中布局")

            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isCanvasExpanded.toggle()
                }
            }) {
                Image(systemName: isCanvasExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(isCanvasExpanded ? "收起画布最小高度" : "扩展画布最小高度")
        }
        .foregroundStyle(ObsidianGraphTheme.textSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(ObsidianGraphTheme.panelBg))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ObsidianGraphTheme.borderHairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
    }

    // MARK: - Obsidian Floating Accordion Settings Drawer

    private var graphControlsDrawer: some View {
        VStack(spacing: 0) {
            // Drawer Title Header
            HStack(spacing: 6) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ObsidianGraphTheme.accent)
                Text("图谱设置")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ObsidianGraphTheme.textPrimary)
                Spacer()
                Button(action: {
                    settings = GraphPhysicsSettings()
                    edgeFilter = .all
                    searchQuery = ""
                    showOnlyDueAndWeak = false
                    highlightedGroup = nil
                    zoom = 1.0
                    pan = .zero
                    controller.syncTopology(nodes: nodes, edges: edges, canvasSize: canvasSize, forceReset: true)
                }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(ObsidianGraphTheme.textSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("恢复 Obsidian 默认参数")

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) { showControlsPanel = false }
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ObsidianGraphTheme.textSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("收起设置面板")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(height: 1)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. Filters Accordion
                    obsidianAccordionSection(title: "筛选", icon: "line.3.horizontal.decrease.circle", isOpen: $sectionFiltersOpen) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(ObsidianGraphTheme.textMuted)
                                TextField("搜索节点 / #标签…", text: $searchQuery)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(ObsidianGraphTheme.textPrimary)
                                if !searchQuery.isEmpty {
                                    Button(action: { searchQuery = "" }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 10))
                                            .foregroundStyle(ObsidianGraphTheme.textMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6).fill(ObsidianGraphTheme.inputBg))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(ObsidianGraphTheme.borderHairline, lineWidth: 1))

                            HStack {
                                Text("连线类别")
                                    .font(.system(size: 11))
                                    .foregroundStyle(ObsidianGraphTheme.textSecondary)
                                Spacer()
                                Picker("连线类型", selection: $edgeFilter) {
                                    ForEach(ObsidianEdgeFilter.allCases) { filter in
                                        Text(filter.rawValue).tag(filter)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .onChange(of: edgeFilter) { newFilter in
                                    if newFilter == .tags && !settings.showTagNodes {
                                        settings.showTagNodes = true
                                    }
                                    controller.reheat(frames: 95)
                                }
                            }

                            drawerToggle("显示 #标签节点", isOn: $settings.showTagNodes)
                            drawerToggle("显示待建 / 孤立节点", isOn: $settings.showOrphanNodes)
                            drawerToggle("仅看到期与薄弱", isOn: $showOnlyDueAndWeak)
                        }
                    }

                    Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(height: 1)

                    // 2. Groups Accordion
                    obsidianAccordionSection(title: "分组配色", icon: "paintpalette", isOpen: $sectionGroupsOpen) {
                        VStack(alignment: .leading, spacing: 5) {
                            if groupCounts.isEmpty {
                                Text("当前过滤范围内暂无节点")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(ObsidianGraphTheme.textMuted)
                            } else {
                                ForEach(groupCounts, id: \.group.id) { entry in
                                    let isSelected = highlightedGroup == entry.group
                                    Button(action: {
                                        withAnimation(.easeInOut(duration: 0.15)) {
                                            highlightedGroup = isSelected ? nil : entry.group
                                        }
                                    }) {
                                        HStack(spacing: 7) {
                                            Circle()
                                                .fill(entry.group.color)
                                                .frame(width: 8, height: 8)
                                            Text(entry.group.label)
                                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(isSelected ? ObsidianGraphTheme.textPrimary : ObsidianGraphTheme.textSecondary)
                                            Spacer()
                                            Text("\(entry.count)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(ObsidianGraphTheme.textMuted)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(isSelected ? entry.group.color.opacity(0.18) : Color.clear)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(isSelected ? entry.group.color.opacity(0.55) : Color.clear, lineWidth: 0.8)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(height: 1)

                    // 3. Display Accordion
                    obsidianAccordionSection(title: "显示", icon: "eye", isOpen: $sectionDisplayOpen) {
                        VStack(alignment: .leading, spacing: 8) {
                            drawerToggle("方向箭头", isOn: $settings.showArrows)
                            drawerToggle("连线标签", isOn: $settings.showEdgeLabels)
                            drawerToggle("背景点阵", isOn: $settings.showDotGrid)

                            forceSlider("文字淡出阈值", value: $settings.labelFadeThreshold, range: 0.45...1.35)
                            forceSlider("节点大小", value: $settings.nodeSizeScale, range: 0.55...1.80)
                            forceSlider("连线粗细", value: $settings.linkThicknessScale, range: 0.55...2.10)

                            Button(action: {
                                isAnimatingGrowth.toggle()
                            }) {
                                HStack(spacing: 6) {
                                    Image(systemName: isAnimatingGrowth ? "stop.fill" : "play.fill")
                                        .font(.system(size: 10))
                                    Text(isAnimatingGrowth ? "停止生长回放" : "播放知识生长动画")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(isAnimatingGrowth ? .white : ObsidianGraphTheme.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(isAnimatingGrowth ? ObsidianGraphTheme.accentSolid : ObsidianGraphTheme.accentSoft)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(height: 1)

                    // 4. Forces Accordion
                    obsidianAccordionSection(title: "力学", icon: "atom", isOpen: $sectionForcesOpen) {
                        VStack(alignment: .leading, spacing: 8) {
                            forceSlider("向心引力", value: $settings.centerForce, range: 0.02...0.24)
                            forceSlider("节点排斥力", value: $settings.repelStrength, range: 0.35...2.4)
                            forceSlider("连线拉力", value: $settings.linkForceStrength, range: 0.35...2.2)
                            forceSlider("连线距离", value: $settings.linkDistanceScale, range: 0.65...1.9)
                        }
                    }
                }
            }

            Rectangle().fill(ObsidianGraphTheme.borderHairline).frame(height: 1)

            // Footer Actions
            HStack(spacing: 6) {
                Button(action: {
                    fitToView()
                }) {
                    Text("居中适配")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ObsidianGraphTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(ObsidianGraphTheme.elevatedPill))
                }
                .buttonStyle(.plain)

                Button(action: {
                    onSyncNotes()
                    onRefresh()
                    controller.reheat(frames: 110)
                }) {
                    Text("同步重建")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(ObsidianGraphTheme.accentSolid))
                }
                .buttonStyle(.plain)
            }
            .padding(10)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(ObsidianGraphTheme.panelBg))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ObsidianGraphTheme.borderStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.36), radius: 14, y: 6)
    }

    private func obsidianAccordionSection<Content: View>(
        title: String,
        icon: String,
        isOpen: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isOpen.wrappedValue.toggle()
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: isOpen.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(ObsidianGraphTheme.textMuted)
                        .frame(width: 10)
                    Image(systemName: icon)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ObsidianGraphTheme.accent)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ObsidianGraphTheme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen.wrappedValue {
                content()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
        }
    }

    private func drawerToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(ObsidianGraphTheme.textSecondary)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(ObsidianGraphTheme.accentSolid)
    }

    private func forceSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(ObsidianGraphTheme.textSecondary)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ObsidianGraphTheme.textMuted)
            }
            Slider(value: value, in: range) { _ in
                controller.reheat(frames: 80)
            }
            .controlSize(.mini)
            .tint(ObsidianGraphTheme.accent)
        }
    }

    // MARK: - Obsidian Vector Canvas Renderer

    private func renderGraph(ctx: inout GraphicsContext, size: CGSize, pulsePhase: CGFloat) {
        let positions = controller.simState.positions
        let currentZoom = effectiveZoom
        let focus = activeFocusID
        let activeNeighbors = neighborSet
        let groupMatches = groupMatchedIDs
        let searchHits = directSearchHitIDs
        let hasFocusOrGroup = (focus != nil) || (highlightedGroup != nil)
        let gapAnalysis = computePrerequisiteGaps(nodes: nodes, edges: edges, focusNodeID: focus)

        // Optional Growth Time-Lapse ("Animate") reveal mask
        let visibleGrowthSet: Set<String>?
        if isAnimatingGrowth && !growthOrder.isEmpty {
            let count = max(1, Int(ceil(Double(growthOrder.count) * growthRevealProgress)))
            visibleGrowthSet = Set(growthOrder.prefix(count))
        } else {
            visibleGrowthSet = nil
        }

        // 1. Subtle world-aligned Obsidian dot grid
        if settings.showDotGrid {
            drawDotGrid(ctx: &ctx, size: size, zoom: currentZoom)
        }

        // 2. Edges & Directional Arrowheads
        let thicknessScale = CGFloat(settings.linkThicknessScale)
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })

        for edge in edges {
            if let visibleGrowthSet, !(visibleGrowthSet.contains(edge.sourceID) && visibleGrowthSet.contains(edge.targetID)) {
                continue
            }
            guard let rawS = positions[edge.sourceID],
                  let rawT = positions[edge.targetID] else { continue }
            let p1 = worldToView(rawS, size: size)
            let p2 = worldToView(rawT, size: size)

            let isEdgeActive: Bool
            if let focus {
                isEdgeActive = (edge.sourceID == focus || edge.targetID == focus)
            } else if highlightedGroup != nil {
                isEdgeActive = groupMatches.contains(edge.sourceID) || groupMatches.contains(edge.targetID)
            } else {
                isEdgeActive = true
            }

            let isPrereqGapEdge = gapAnalysis.gapEdgeIDs.contains(edge.id)
            let edgeColor: Color
            if hasFocusOrGroup {
                if isEdgeActive {
                    switch edge.kind {
                    case .hierarchy, .wikilink: edgeColor = ObsidianGraphTheme.accent.opacity(0.84)
                    case .wrongLink: edgeColor = ObsidianGraphTheme.wrongQuestion.opacity(0.86)
                    case .tagLink: edgeColor = ObsidianGraphTheme.tag.opacity(0.82)
                    }
                } else {
                    edgeColor = Color(hex: 0xAAAAA6).opacity(0.065)
                }
            } else {
                switch edge.kind {
                case .hierarchy: edgeColor = Color(hex: 0xAAAAA6).opacity(0.20)
                case .wikilink: edgeColor = ObsidianGraphTheme.accent.opacity(0.30)
                case .wrongLink: edgeColor = ObsidianGraphTheme.wrongQuestion.opacity(0.32)
                case .tagLink: edgeColor = ObsidianGraphTheme.tag.opacity(0.24)
                }
            }

            let lineWidth: CGFloat = (hasFocusOrGroup && isEdgeActive ? 1.25 : 0.75) * thicknessScale
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)

            let effectiveStrokeColor = isPrereqGapEdge
                ? ObsidianGraphTheme.prereqGap.opacity(isEdgeActive ? 0.85 : 0.20)
                : edgeColor

            if isPrereqGapEdge {
                ctx.stroke(
                    path,
                    with: .color(effectiveStrokeColor),
                    style: StrokeStyle(
                        lineWidth: (isEdgeActive ? 1.45 : 0.95) * thicknessScale,
                        lineCap: .round,
                        dash: [4, 3.5]
                    )
                )
            } else {
                ctx.stroke(path, with: .color(effectiveStrokeColor), lineWidth: lineWidth)
            }

            // Directional arrowhead on target node perimeter
            if settings.showArrows, let targetNode = nodeByID[edge.targetID] {
                let targetIsHighlighted = (edge.targetID == selectedNodeID || edge.targetID == hoveredNodeID)
                let targetR = nodeRadius(for: targetNode, highlighted: targetIsHighlighted)
                drawArrowhead(
                    ctx: &ctx,
                    from: p1,
                    to: p2,
                    targetRadius: targetR,
                    color: effectiveStrokeColor,
                    thicknessScale: thicknessScale
                )
            }

            if settings.showEdgeLabels && isEdgeActive && (!edge.label.isEmpty || isPrereqGapEdge) {
                let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
                let labelText = edge.label.isEmpty ? "前置缺口" : edge.label
                let resolved = ctx.resolve(
                    Text(labelText)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(
                            (isPrereqGapEdge ? Color(hex: 0xFCD34D) : ObsidianGraphTheme.textSecondary).opacity(0.92)
                        )
                )
                let textSize = resolved.measure(in: size)
                let pillRect = CGRect(
                    x: mid.x - textSize.width * 0.5 - 5,
                    y: mid.y - textSize.height * 0.5 - 2,
                    width: textSize.width + 10,
                    height: textSize.height + 4
                )
                ctx.fill(
                    Path(roundedRect: pillRect, cornerRadius: 4),
                    with: .color(ObsidianGraphTheme.canvasOuter.opacity(0.84))
                )
                ctx.draw(resolved, at: mid, anchor: .center)
            }
        }

        // 3. Nodes & Labels
        let fadeCenter = settings.labelFadeThreshold
        let rawZoomAlpha = min(1.0, max(0.0, (Double(currentZoom) - (fadeCenter - 0.18)) / 0.30))

        for node in nodes {
            if let visibleGrowthSet, !visibleGrowthSet.contains(node.id) {
                continue
            }
            guard let rawPt = positions[node.id] else { continue }
            let pt = worldToView(rawPt, size: size)
            let isSelected = node.id == selectedNodeID
            let isHovered = node.id == hoveredNodeID

            let isNodeFocused: Bool
            if focus != nil {
                isNodeFocused = activeNeighbors.contains(node.id)
            } else if highlightedGroup != nil {
                isNodeFocused = groupMatches.contains(node.id)
            } else {
                isNodeFocused = true
            }

            let isPrereqGapNode = gapAnalysis.gapNodeIDs.contains(node.id)
            let isSearchDirectHit = searchHits.contains(node.id)
            let nodeAlpha: Double = isNodeFocused ? 1.0 : 0.16

            let radius = nodeRadius(for: node, highlighted: isSelected || isHovered)
            let baseColor = nodeColor(for: node)
            let color = baseColor.opacity(nodeAlpha)

            // Subtle breathing ring for spaced-repetition due nodes
            if node.isDueForReview {
                let pulseRadius = radius + 2.2 + 1.8 * pulsePhase
                let pulseRect = CGRect(
                    x: pt.x - pulseRadius,
                    y: pt.y - pulseRadius,
                    width: pulseRadius * 2,
                    height: pulseRadius * 2
                )
                let ringAlpha = (0.24 + 0.34 * (1.0 - Double(pulsePhase))) * nodeAlpha
                ctx.stroke(
                    Path(ellipseIn: pulseRect),
                    with: .color(ObsidianGraphTheme.dueAlert.opacity(ringAlpha)),
                    lineWidth: 1.1
                )
            } else if isPrereqGapNode {
                let gapRadius = radius + 2.4
                let gapRect = CGRect(
                    x: pt.x - gapRadius,
                    y: pt.y - gapRadius,
                    width: gapRadius * 2,
                    height: gapRadius * 2
                )
                ctx.stroke(
                    Path(ellipseIn: gapRect),
                    with: .color(ObsidianGraphTheme.prereqGap.opacity(0.82 * nodeAlpha)),
                    style: StrokeStyle(lineWidth: 1.0, dash: [3, 2])
                )
            }

            // Tight single Obsidian amethyst glow on selected/hovered nodes
            if isSelected || isHovered {
                let glowR = radius + 3.6
                let glowRect = CGRect(x: pt.x - glowR, y: pt.y - glowR, width: glowR * 2, height: glowR * 2)
                ctx.fill(Path(ellipseIn: glowRect), with: .color(ObsidianGraphTheme.accent.opacity(0.22)))
            }

            // Direct search match cyan indicator ring
            if isSearchDirectHit && !(isSelected || isHovered) {
                let hitR = radius + 2.5
                let hitRect = CGRect(x: pt.x - hitR, y: pt.y - hitR, width: hitR * 2, height: hitR * 2)
                ctx.stroke(Path(ellipseIn: hitRect), with: .color(ObsidianGraphTheme.searchHit.opacity(0.90 * nodeAlpha)), lineWidth: 1.2)
            }

            let circleRect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
            let isUnresolvedStub = (node.kind == .obsidianNote && node.filePath == nil)

            if isUnresolvedStub {
                // Authentic Obsidian unresolved link style: hollow dark body + fine dashed stone outline
                ctx.fill(Path(ellipseIn: circleRect), with: .color(ObsidianGraphTheme.canvasBase.opacity(nodeAlpha)))
                ctx.stroke(
                    Path(ellipseIn: circleRect),
                    with: .color(ObsidianGraphTheme.unlearned.opacity(0.88 * nodeAlpha)),
                    style: StrokeStyle(lineWidth: 1.0, dash: [2.5, 2.0])
                )
            } else {
                ctx.fill(Path(ellipseIn: circleRect), with: .color(color))

                if isSelected || isHovered {
                    ctx.stroke(
                        Path(ellipseIn: circleRect),
                        with: .color(Color(hex: 0xE4DAFF)),
                        lineWidth: 1.2
                    )
                }
            }

            // Sleek coral micro-pip for error-gene hotspots (full details live in preview & inspector)
            if node.errorGeneCount > 0 {
                let pipCenter = CGPoint(x: pt.x + radius * 0.85, y: pt.y - radius * 0.85)
                let pipR: CGFloat = 2.1
                let pipRect = CGRect(x: pipCenter.x - pipR, y: pipCenter.y - pipR, width: pipR * 2, height: pipR * 2)
                ctx.fill(Path(ellipseIn: pipRect), with: .color(ObsidianGraphTheme.dueAlert.opacity(nodeAlpha)))
                ctx.stroke(Path(ellipseIn: pipRect), with: .color(ObsidianGraphTheme.canvasOuter.opacity(nodeAlpha)), lineWidth: 1.0)
            }

            // Obsidian continuous label fade + subtle drop-shadowed typography (no boxy border pill)
            let isMajorNode = node.kind == .root || node.degree >= 3 || node.isDueForReview || node.errorGeneCount > 0
            let labelAlpha: Double
            if isSelected || isHovered {
                labelAlpha = 1.0
            } else if hasFocusOrGroup {
                labelAlpha = isNodeFocused ? max(0.85, rawZoomAlpha) : 0.0
            } else if isMajorNode && nodes.count <= 22 {
                labelAlpha = max(0.76, rawZoomAlpha)
            } else {
                labelAlpha = rawZoomAlpha
            }

            if labelAlpha > 0.04 {
                let rawTitle = node.title
                let displayTitle: String
                if isSelected || isHovered || rawTitle.count <= 16 {
                    displayTitle = rawTitle
                } else {
                    displayTitle = String(rawTitle.prefix(15)) + "…"
                }

                let isEmphasis = isSelected || isHovered || node.kind == .root
                let textColor = (isSelected || isHovered)
                    ? Color(hex: 0xF4F4F8)
                    : Color(hex: 0xB8B8C2).opacity(labelAlpha)

                let labelPos = CGPoint(x: pt.x, y: pt.y + radius + 8.5)
                let fontSize: CGFloat = (isSelected || isHovered) ? 11.0 : (node.kind == .root ? 10.5 : 10.0)
                let fontWeight: Font.Weight = isEmphasis ? .semibold : .regular

                let shadowLabel = Text(displayTitle)
                    .font(.system(size: fontSize, weight: fontWeight))
                    .foregroundColor(Color.black.opacity(0.75 * labelAlpha))
                ctx.draw(ctx.resolve(shadowLabel), at: CGPoint(x: labelPos.x, y: labelPos.y + 1.0), anchor: .center)

                let label = Text(displayTitle)
                    .font(.system(size: fontSize, weight: fontWeight))
                    .foregroundColor(textColor)
                ctx.draw(ctx.resolve(label), at: labelPos, anchor: .center)
            }
        }
    }

    private func drawDotGrid(ctx: inout GraphicsContext, size: CGSize, zoom: CGFloat) {
        let worldStep: CGFloat = zoom < 0.72 ? 48 : 28
        let topLeft = viewToWorld(.zero, size: size)
        let bottomRight = viewToWorld(CGPoint(x: size.width, y: size.height), size: size)

        let startX = floor(topLeft.x / worldStep) * worldStep
        let endX = ceil(bottomRight.x / worldStep) * worldStep
        let startY = floor(topLeft.y / worldStep) * worldStep
        let endY = ceil(bottomRight.y / worldStep) * worldStep

        // Guard against extreme iteration count
        let cols = Int((endX - startX) / worldStep)
        let rows = Int((endY - startY) / worldStep)
        guard cols <= 90 && rows <= 90 else { return }

        var dotsPath = Path()
        var wx = startX
        while wx <= endX {
            var wy = startY
            while wy <= endY {
                let sp = worldToView(CGPoint(x: wx, y: wy), size: size)
                dotsPath.addEllipse(in: CGRect(x: sp.x - 0.8, y: sp.y - 0.8, width: 1.6, height: 1.6))
                wy += worldStep
            }
            wx += worldStep
        }
        ctx.fill(dotsPath, with: .color(ObsidianGraphTheme.dotGrid))
    }

    private func drawArrowhead(
        ctx: inout GraphicsContext,
        from p1: CGPoint,
        to p2: CGPoint,
        targetRadius: CGFloat,
        color: Color,
        thicknessScale: CGFloat
    ) {
        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let len = hypot(dx, dy)
        guard len > targetRadius + 11 else { return }

        let ux = dx / len
        let uy = dy / len
        let px = -uy
        let py = ux

        let tipOffset = targetRadius + 2.5
        let tip = CGPoint(x: p2.x - ux * tipOffset, y: p2.y - uy * tipOffset)
        let arrowLen = max(4.0, 4.8 * thicknessScale)
        let halfW = max(1.9, 2.4 * thicknessScale)

        let baseCenter = CGPoint(x: tip.x - ux * arrowLen, y: tip.y - uy * arrowLen)
        let left = CGPoint(x: baseCenter.x + px * halfW, y: baseCenter.y + py * halfW)
        let right = CGPoint(x: baseCenter.x - px * halfW, y: baseCenter.y - py * halfW)

        var tri = Path()
        tri.move(to: tip)
        tri.addLine(to: left)
        tri.addLine(to: right)
        tri.closeSubpath()
        ctx.fill(tri, with: .color(color))
    }

    // MARK: - Camera Helpers & Scroll-Wheel Cursor Zoom

    private func fitToView() {
        let fit = GraphPhysicsEngine.computeFitTransform(
            positions: controller.simState.positions,
            canvasSize: canvasSize,
            padding: 62
        )
        withAnimation(.easeOut(duration: 0.24)) {
            zoom = fit.zoom
            gestureZoom = 1.0
            pan = fit.pan
        }
    }

    private func focusOnSelectedNode(size: CGSize) {
        guard let targetID = selectedNodeID,
              let worldPt = controller.simState.positions[targetID] else { return }
        let z = effectiveZoom
        withAnimation(.easeOut(duration: 0.24)) {
            pan = CGSize(
                width: (size.width * 0.5 - worldPt.x) * z,
                height: (size.height * 0.5 - worldPt.y) * z
            )
        }
    }

    private func installScrollMonitorIfNeeded(canvasSizeProvider: @escaping () -> CGSize) {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard isCanvasHovered && !isDrawerHovered else { return event }
            let rawDelta = event.hasPreciseScrollingDeltas
                ? event.scrollingDeltaY * 0.006
                : event.scrollingDeltaY * 0.06
            guard abs(rawDelta) > 0.001 else { return event }

            let oldZ = effectiveZoom
            let scale = max(0.80, min(1.25, 1.0 + rawDelta))
            let newZ = min(2.6, max(0.45, zoom * scale))
            guard abs(newZ - oldZ) > 0.0001 else { return nil }

            let sz = canvasSizeProvider()
            let cx = sz.width * 0.5
            let cy = sz.height * 0.5
            let pivot = lastHoverPoint ?? CGPoint(x: cx, y: cy)
            let ratio = newZ / oldZ

            pan = CGSize(
                width: (pivot.x - cx) - ((pivot.x - cx) - pan.width) * ratio,
                height: (pivot.y - cy) - ((pivot.y - cy) - pan.height) * ratio
            )
            zoom = newZ
            gestureZoom = 1.0
            return nil
        }
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    // MARK: - Hit Testing & Camera Transform

    private func worldToView(_ pt: CGPoint, size: CGSize) -> CGPoint {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let z = effectiveZoom
        return CGPoint(
            x: cx + (pt.x - cx) * z + pan.width,
            y: cy + (pt.y - cy) * z + pan.height
        )
    }

    private func viewToWorld(_ pt: CGPoint, size: CGSize) -> CGPoint {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        let z = effectiveZoom
        return CGPoint(
            x: cx + (pt.x - pan.width - cx) / z,
            y: cy + (pt.y - pan.height - cy) / z
        )
    }

    private func hitTestNode(at viewPt: CGPoint, size: CGSize) -> ObsidianGraphNode? {
        let positions = controller.simState.positions
        var best: (node: ObsidianGraphNode, dist: CGFloat)? = nil
        for node in nodes {
            guard let raw = positions[node.id] else { continue }
            let screen = worldToView(raw, size: size)
            let hitR = max(12.0, nodeRadius(for: node, highlighted: false) + 7.5)
            let d = hypot(viewPt.x - screen.x, viewPt.y - screen.y)
            if d <= hitR && (best == nil || d < best!.dist) {
                best = (node, d)
            }
        }
        return best?.node
    }

    private func nodeRadius(for node: ObsidianGraphNode, highlighted: Bool) -> CGFloat {
        let degFactor = sqrt(Double(max(0, node.degree)))
        let base: CGFloat
        switch node.kind {
        case .root: base = 6.8
        case .branch: base = 4.6 + CGFloat(min(2.0, degFactor * 0.65))
        case .obsidianNote: base = 3.8 + CGFloat(min(2.6, degFactor * 0.80))
        case .wrongQuestion: base = 4.0 + CGFloat(min(1.8, degFactor * 0.55))
        case .tag: base = 3.2 + CGFloat(min(2.0, degFactor * 0.65))
        case .leaf: base = 3.4 + CGFloat(min(2.4, degFactor * 0.75))
        }
        let scaled = base * CGFloat(settings.nodeSizeScale)
        return highlighted ? scaled + 1.1 : scaled
    }

    private func nodeColor(for node: ObsidianGraphNode) -> Color {
        switch node.kind {
        case .root: return ObsidianGraphTheme.root
        case .obsidianNote: return node.filePath == nil ? ObsidianGraphTheme.unlearned : ObsidianGraphTheme.obsidianNote
        case .wrongQuestion: return ObsidianGraphTheme.wrongQuestion
        case .tag: return ObsidianGraphTheme.tag
        case .branch, .leaf:
            switch node.mastery {
            case .mastered: return ObsidianGraphTheme.mastered
            case .needsReview: return ObsidianGraphTheme.needsReview
            case .unlearned: return ObsidianGraphTheme.unlearned
            }
        }
    }
}

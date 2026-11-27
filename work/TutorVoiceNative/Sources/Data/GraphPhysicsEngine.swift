import CoreGraphics
import Foundation

// MARK: - Obsidian-Style Live Spring Physics & Graph Topology Filtering

struct GraphPhysicsSettings: Equatable {
    var repelStrength: Double = 1.15
    var linkDistanceScale: Double = 1.0
    var linkForceStrength: Double = 1.0
    var centerForce: Double = 0.08
    var labelFadeThreshold: Double = 0.72
    var showTagNodes: Bool = false
    var showOrphanNodes: Bool = true
    var showEdgeLabels: Bool = false
    var nodeSizeScale: Double = 1.0
    var linkThicknessScale: Double = 1.0
    var showArrows: Bool = false
    var showDotGrid: Bool = false
}

enum ObsidianEdgeFilter: String, CaseIterable, Identifiable {
    case all = "全部连线"
    case wikilinks = "[[WikiLink]]"
    case tags = "#标签关联"
    case hierarchy = "知识层级"
    case wrongLinks = "错题回链"

    var id: String { rawValue }
}

enum GraphScopeMode: String, CaseIterable, Identifiable {
    case courseGlobal = "当前学科全图谱"
    case localNeighborhood = "局部关系图谱"
    case allCoursesGlobal = "全库全部 .md 图谱"

    var id: String { rawValue }
}

final class GraphSimulationState {
    var positions: [String: CGPoint] = [:]
    var velocities: [String: CGVector] = [:]
    var kineticEnergy: Double = 0
    var pinnedNodeID: String? = nil

    func reset() {
        positions.removeAll()
        velocities.removeAll()
        kineticEnergy = 0
        pinnedNodeID = nil
    }
}

enum GraphPhysicsEngine {
    static func seedPositions(
        for nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge],
        canvasSize: CGSize,
        preserving existing: [String: CGPoint] = [:],
        preservingVelocities: [String: CGVector] = [:]
    ) -> (positions: [String: CGPoint], velocities: [String: CGVector]) {
        guard !nodes.isEmpty else { return ([:], [:]) }
        let width = max(420.0, Double(canvasSize.width))
        let height = max(320.0, Double(canvasSize.height))
        let centerX = width * 0.5
        let centerY = height * 0.5

        var positions: [String: CGPoint] = [:]
        var velocities: [String: CGVector] = [:]
        let minDim = min(width, height)
        let clampX: (Double) -> CGFloat = { CGFloat(min(max(36.0, $0), width - 36.0)) }
        let clampY: (Double) -> CGFloat = { CGFloat(min(max(36.0, $0), height - 36.0)) }

        var adjacency: [String: [String]] = [:]
        for edge in edges {
            adjacency[edge.sourceID, default: []].append(edge.targetID)
            adjacency[edge.targetID, default: []].append(edge.sourceID)
        }

        var placedAngles: [String: Double] = [:]

        // Seed preserved nodes first so new neighbors cluster naturally around them
        for node in nodes {
            if let old = existing[node.id], !old.x.isNaN, !old.y.isNaN {
                let cx = clampX(Double(old.x))
                let cy = clampY(Double(old.y))
                positions[node.id] = CGPoint(x: cx, y: cy)
                velocities[node.id] = preservingVelocities[node.id] ?? .zero
                placedAngles[node.id] = atan2(Double(cy) - centerY, Double(cx) - centerX)
            }
        }

        // 1. Root anchors at center when unplaced
        let unplacedRoots = nodes.filter { positions[$0.id] == nil && $0.kind == .root }
        for (idx, node) in unplacedRoots.enumerated() {
            if existing.isEmpty && idx == 0 {
                positions[node.id] = CGPoint(x: centerX, y: centerY)
                placedAngles[node.id] = 0
            } else {
                let angle = (Double(idx) / Double(max(1, unplacedRoots.count))) * Double.pi * 2.0
                let r = minDim * 0.14
                positions[node.id] = CGPoint(
                    x: clampX(centerX + cos(angle) * r * 1.15),
                    y: clampY(centerY + sin(angle) * r * 0.90)
                )
                placedAngles[node.id] = angle
            }
            velocities[node.id] = .zero
        }

        // 2. Branch nodes evenly distributed on inner topic ring
        let unplacedBranches = nodes.filter { positions[$0.id] == nil && $0.kind == .branch }
        for (idx, node) in unplacedBranches.enumerated() {
            let baseAngle = (Double(idx) / Double(max(1, unplacedBranches.count))) * Double.pi * 2.0
            let hashJitter = Double((abs(stableHash(node.id)) % 19) - 9) * 0.025
            let angle = baseAngle + hashJitter
            let r = minDim * 0.21 + Double((abs(stableHash(node.id)) % 17) - 8)
            positions[node.id] = CGPoint(
                x: clampX(centerX + cos(angle) * r * 1.16),
                y: clampY(centerY + sin(angle) * r * 0.90)
            )
            placedAngles[node.id] = angle
            velocities[node.id] = .zero
        }

        // 3. Cluster leaves, notes, wrong questions, and tags around their first placed neighbor
        var siblingOffsets: [String: Int] = [:]
        let remaining = nodes.filter { positions[$0.id] == nil }
        for (idx, node) in remaining.enumerated() {
            let ringRatio: Double
            switch node.kind {
            case .root: ringRatio = 0.10
            case .branch: ringRatio = 0.21
            case .leaf: ringRatio = 0.34
            case .obsidianNote: ringRatio = node.filePath == nil ? 0.43 : 0.35
            case .wrongQuestion: ringRatio = 0.40
            case .tag: ringRatio = 0.44
            }

            let anchorID = adjacency[node.id]?.first(where: { placedAngles[$0] != nil })
            let angle: Double
            if let anchorID, let anchorAngle = placedAngles[anchorID] {
                let slot = siblingOffsets[anchorID, default: 0]
                siblingOffsets[anchorID] = slot + 1
                let signedIndex = slot % 2 == 0 ? Double(slot / 2) : -Double((slot + 1) / 2)
                let hashFine = Double((abs(stableHash(node.id)) % 13) - 6) * 0.03
                angle = anchorAngle + signedIndex * 0.32 + hashFine
            } else {
                let fallbackBase = (Double(idx) / Double(max(1, remaining.count))) * Double.pi * 2.0
                let hashFine = Double((abs(stableHash(node.id)) % 23) - 11) * 0.04
                angle = fallbackBase + hashFine
            }

            let radialJitter = Double((abs(stableHash(node.id)) % 25) - 12)
            let rx = minDim * ringRatio + radialJitter
            positions[node.id] = CGPoint(
                x: clampX(centerX + cos(angle) * rx * 1.15),
                y: clampY(centerY + sin(angle) * rx * 0.88)
            )
            placedAngles[node.id] = angle
            velocities[node.id] = .zero
        }

        // Run a brief initial relaxation if completely fresh so first frame looks balanced
        if existing.isEmpty {
            let dummyState = GraphSimulationState()
            dummyState.positions = positions
            dummyState.velocities = velocities
            let defaults = GraphPhysicsSettings()
            for _ in 0..<55 {
                _ = stepSimulation(
                    state: dummyState,
                    nodes: nodes,
                    edges: edges,
                    canvasSize: canvasSize,
                    settings: defaults
                )
            }
            return (dummyState.positions, dummyState.velocities)
        }

        return (positions, velocities)
    }

    /// Advances one velocity-Verlet / damped spring tick; returns remaining kinetic energy.
    @discardableResult
    static func stepSimulation(
        state: GraphSimulationState,
        nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge],
        canvasSize: CGSize,
        settings: GraphPhysicsSettings
    ) -> Double {
        guard !nodes.isEmpty else {
            state.kineticEnergy = 0
            return 0
        }

        let width = max(420.0, Double(canvasSize.width))
        let height = max(320.0, Double(canvasSize.height))
        let centerX = width * 0.5
        let centerY = height * 0.5
        let padding = 40.0
        let cushionInset = padding + 34.0
        let cushionStrength = 0.14

        var forces: [String: CGVector] = Dictionary(minimumCapacity: nodes.count)
        for node in nodes {
            forces[node.id] = .zero
        }

        let area = width * height
        let idealK = sqrt(area / Double(max(6, nodes.count))) * 0.68 * settings.linkDistanceScale
        let repelScale = max(0.25, settings.repelStrength)

        // 1. Pairwise Coulomb repulsion + soft minimum collision separation
        for i in 0..<nodes.count {
            let v = nodes[i]
            guard let posV = state.positions[v.id] else { continue }
            for j in (i + 1)..<nodes.count {
                let u = nodes[j]
                guard let posU = state.positions[u.id] else { continue }
                var dx = Double(posV.x - posU.x)
                var dy = Double(posV.y - posU.y)
                if abs(dx) < 0.01 && abs(dy) < 0.01 {
                    dx = 0.5
                    dy = -0.5
                }
                let distSq = max(36.0, dx * dx + dy * dy)
                let dist = sqrt(distSq)
                let hubBoost = 1.0 + Double(min(6, v.degree + u.degree)) * 0.06
                var repulse = ((idealK * idealK) / distSq) * repelScale * 0.42 * hubBoost
                if dist < 44.0 {
                    repulse += (44.0 - dist) * 0.45
                }
                let fx = (dx / dist) * repulse
                let fy = (dy / dist) * repulse
                forces[v.id]?.dx += fx
                forces[v.id]?.dy += fy
                forces[u.id]?.dx -= fx
                forces[u.id]?.dy -= fy
            }
        }

        // 2. Hooke's law springs along active edges
        let springStrength = max(0.15, settings.linkForceStrength) * 0.075
        for edge in edges {
            guard let posS = state.positions[edge.sourceID],
                  let posT = state.positions[edge.targetID] else { continue }
            let dx = Double(posT.x - posS.x)
            let dy = Double(posT.y - posS.y)
            let dist = max(1.0, hypot(dx, dy))
            let targetLength: Double
            let weight: Double
            switch edge.kind {
            case .hierarchy:
                targetLength = idealK * 0.78
                weight = 1.25
            case .wikilink:
                targetLength = idealK * 0.95
                weight = 1.0
            case .tagLink:
                targetLength = idealK * 1.15
                weight = 0.55
            case .wrongLink:
                targetLength = idealK * 0.88
                weight = 0.9
            }
            let stretch = dist - targetLength
            let forceMag = stretch * springStrength * weight
            let fx = (dx / dist) * forceMag
            let fy = (dy / dist) * forceMag
            forces[edge.sourceID]?.dx += fx
            forces[edge.sourceID]?.dy += fy
            forces[edge.targetID]?.dx -= fx
            forces[edge.targetID]?.dy -= fy
        }

        // 3. Center gravity + velocity integration with damping
        let damping = 0.80
        let maxSpeed = 24.0
        var totalEnergy = 0.0

        for node in nodes {
            if state.pinnedNodeID == node.id {
                state.velocities[node.id] = .zero
                continue
            }
            guard var pos = state.positions[node.id],
                  let f = forces[node.id] else { continue }

            let gx = (centerX - Double(pos.x)) * settings.centerForce
            let gy = (centerY - Double(pos.y)) * settings.centerForce

            // Soft inward boundary cushion so nodes settle in rounded constellations rather than flattening on edges
            var bx = 0.0
            var by = 0.0
            let px = Double(pos.x)
            let py = Double(pos.y)
            if px < cushionInset {
                bx += (cushionInset - px) * cushionStrength
            } else if px > width - cushionInset {
                bx -= (px - (width - cushionInset)) * cushionStrength
            }
            if py < cushionInset {
                by += (cushionInset - py) * cushionStrength
            } else if py > height - cushionInset {
                by -= (py - (height - cushionInset)) * cushionStrength
            }

            var vel = state.velocities[node.id] ?? .zero
            vel.dx = (vel.dx + f.dx + gx + bx) * damping
            vel.dy = (vel.dy + f.dy + gy + by) * damping

            let speed = hypot(vel.dx, vel.dy)
            if speed > maxSpeed {
                vel.dx = (vel.dx / speed) * maxSpeed
                vel.dy = (vel.dy / speed) * maxSpeed
            }
            // Snap sub-pixel micro jitter cleanly
            if speed < 0.03 {
                vel = .zero
            }

            pos.x = CGFloat(min(width - padding, max(padding, Double(pos.x) + vel.dx)))
            pos.y = CGFloat(min(height - padding, max(padding, Double(pos.y) + vel.dy)))
            state.positions[node.id] = pos
            state.velocities[node.id] = vel
            totalEnergy += vel.dx * vel.dx + vel.dy * vel.dy
        }

        state.kineticEnergy = totalEnergy
        return totalEnergy
    }

    /// Filters a full graph snapshot according to Scope, Search, Orphans, Tags, and Edge type.
    static func filterSnapshot(
        _ snapshot: ObsidianGraphSnapshot,
        scope: GraphScopeMode,
        localCenterID: String?,
        localDepth: Int,
        searchQuery: String,
        edgeFilter: ObsidianEdgeFilter,
        settings: GraphPhysicsSettings
    ) -> (nodes: [ObsidianGraphNode], edges: [ObsidianGraphEdge]) {
        // 1. Edge filter by category
        var activeEdges = snapshot.edges.filter { edge in
            switch edgeFilter {
            case .all: return true
            case .wikilinks: return edge.kind == .wikilink
            case .tags: return edge.kind == .tagLink
            case .hierarchy: return edge.kind == .hierarchy
            case .wrongLinks: return edge.kind == .wrongLink
            }
        }

        var candidateNodes = snapshot.nodes
        if !settings.showTagNodes && edgeFilter != .tags {
            candidateNodes = candidateNodes.filter { $0.kind != .tag }
            let allowedIDs = Set(candidateNodes.map(\.id))
            activeEdges = activeEdges.filter { allowedIDs.contains($0.sourceID) && allowedIDs.contains($0.targetID) }
        }

        // 2. Scope: Local Neighborhood N-hop BFS centered on active node
        if scope == .localNeighborhood, let centerID = localCenterID ?? candidateNodes.first?.id {
            let depthLimit = max(1, min(2, localDepth))
            var visited: Set<String> = [centerID]
            var frontier: Set<String> = [centerID]
            for _ in 0..<depthLimit {
                var nextFrontier: Set<String> = []
                for edge in activeEdges {
                    if frontier.contains(edge.sourceID) && !visited.contains(edge.targetID) {
                        visited.insert(edge.targetID)
                        nextFrontier.insert(edge.targetID)
                    }
                    if frontier.contains(edge.targetID) && !visited.contains(edge.sourceID) {
                        visited.insert(edge.sourceID)
                        nextFrontier.insert(edge.sourceID)
                    }
                }
                frontier = nextFrontier
                if frontier.isEmpty { break }
            }
            candidateNodes = candidateNodes.filter { visited.contains($0.id) }
            activeEdges = activeEdges.filter { visited.contains($0.sourceID) && visited.contains($0.targetID) }
        }

        // 3. Search highlight / filter (include matches + their 1-hop neighbors so context remains intelligible)
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !trimmedQuery.isEmpty {
            let directMatchIDs = Set(
                candidateNodes
                    .filter {
                        $0.title.lowercased().contains(trimmedQuery)
                        || $0.excerpt.lowercased().contains(trimmedQuery)
                        || $0.tags.contains(where: { $0.lowercased().contains(trimmedQuery) })
                    }
                    .map(\.id)
            )
            var includedIDs = directMatchIDs
            for edge in activeEdges {
                if directMatchIDs.contains(edge.sourceID) { includedIDs.insert(edge.targetID) }
                if directMatchIDs.contains(edge.targetID) { includedIDs.insert(edge.sourceID) }
            }
            candidateNodes = candidateNodes.filter { includedIDs.contains($0.id) }
            activeEdges = activeEdges.filter { includedIDs.contains($0.sourceID) && includedIDs.contains($0.targetID) }
        }

        // 4. Orphan / Unresolved toggle
        if !settings.showOrphanNodes {
            var connectedIDs = Set<String>()
            for edge in activeEdges {
                connectedIDs.insert(edge.sourceID)
                connectedIDs.insert(edge.targetID)
            }
            candidateNodes = candidateNodes.filter { node in
                // Keep real nodes with edges, hide uncreated stub notes or 0-degree nodes
                let hasFileOrKnowledge = node.filePath != nil || node.linkedNodeID != nil || node.wrongQuestionID != nil
                return connectedIDs.contains(node.id) && (hasFileOrKnowledge || node.kind == .tag)
            }
            let remainingIDs = Set(candidateNodes.map(\.id))
            activeEdges = activeEdges.filter { remainingIDs.contains($0.sourceID) && remainingIDs.contains($0.targetID) }
        }

        return (candidateNodes, activeEdges)
    }

    /// Computes a zoom and pan offset that frames all simulated nodes inside `canvasSize`.
    static func computeFitTransform(
        positions: [String: CGPoint],
        canvasSize: CGSize,
        padding: CGFloat = 56
    ) -> (zoom: CGFloat, pan: CGSize) {
        let validPoints = positions.values.filter { !$0.x.isNaN && !$0.y.isNaN }
        guard !validPoints.isEmpty else { return (1.0, .zero) }

        let width = max(240.0, canvasSize.width)
        let height = max(200.0, canvasSize.height)
        let cx = width * 0.5
        let cy = height * 0.5

        var minX = validPoints[0].x
        var maxX = validPoints[0].x
        var minY = validPoints[0].y
        var maxY = validPoints[0].y
        for pt in validPoints {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }

        let spanX = max(80.0, maxX - minX)
        let spanY = max(80.0, maxY - minY)
        let availW = max(120.0, width - padding * 2)
        let availH = max(100.0, height - padding * 2)
        let rawZoom = min(availW / spanX, availH / spanY)
        let zoom = min(1.6, max(0.55, rawZoom))

        let boxMidX = (minX + maxX) * 0.5
        let boxMidY = (minY + maxY) * 0.5
        let pan = CGSize(
            width: (cx - boxMidX) * zoom,
            height: (cy - boxMidY) * zoom
        )
        return (zoom, pan)
    }

    /// Returns a BFS reveal order starting from root (or highest-degree node) for time-lapse playback.
    static func buildGrowthOrder(
        nodes: [ObsidianGraphNode],
        edges: [ObsidianGraphEdge]
    ) -> [String] {
        guard !nodes.isEmpty else { return [] }
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var adj: [String: [String]] = [:]
        for edge in edges {
            if nodeByID[edge.sourceID] != nil && nodeByID[edge.targetID] != nil {
                adj[edge.sourceID, default: []].append(edge.targetID)
                adj[edge.targetID, default: []].append(edge.sourceID)
            }
        }

        let sortedNodes = nodes.sorted { lhs, rhs in
            if (lhs.kind == .root) != (rhs.kind == .root) {
                return lhs.kind == .root
            }
            if lhs.degree != rhs.degree {
                return lhs.degree > rhs.degree
            }
            return lhs.title < rhs.title
        }

        var visited: Set<String> = []
        var order: [String] = []
        order.reserveCapacity(nodes.count)

        for seed in sortedNodes where !visited.contains(seed.id) {
            var queue: [String] = [seed.id]
            visited.insert(seed.id)
            var head = 0
            while head < queue.count {
                let curr = queue[head]
                head += 1
                order.append(curr)
                let neighbors = (adj[curr] ?? []).sorted { a, b in
                    let da = nodeByID[a]?.degree ?? 0
                    let db = nodeByID[b]?.degree ?? 0
                    if da != db { return da > db }
                    return (nodeByID[a]?.title ?? a) < (nodeByID[b]?.title ?? b)
                }
                for next in neighbors where !visited.contains(next) {
                    visited.insert(next)
                    queue.append(next)
                }
            }
        }
        return order
    }

    private static func stableHash(_ text: String) -> Int {
        var hash = 5381
        for byte in text.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return hash
    }
}

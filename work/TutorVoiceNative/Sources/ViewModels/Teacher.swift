import SwiftUI
import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

// MARK: - Teacher Brain & Universal Learning Controller

@MainActor
final class Teacher: NSObject, ObservableObject {
    @Published var courses: [SubjectCourse] = []
    @Published var currentCourseIndex: Int = 0
    @Published var enabledModulesByCourse: [String: [LearningModule]] = [:]
    @Published var activeModule: LearningModule = .current

    @Published var stepIndex = 0
    @Published var started = false
    @Published var stateText = "准备就绪 · 点 ▶ 开始一对一语音课"
    @Published var caption = "老师会先清一道到期错题，讲一小段，然后停下来听你用语音回答。"
    @Published var spokenText = ""
    @Published var currentBoard: [String] = [] {
        didSet {
            // Any direct board write (quizzes, labs, gate cards) is fully visible by default.
            // `publishBoard` then deliberately rewinds this for stepped "write while talking" reveals.
            if !isPublishingSteppedBoard {
                boardRevealCount = currentBoard.count
            }
        }
    }
    @Published private(set) var boardRevealCount: Int = 0
    @Published private(set) var boardHighlightLineIndexes: Set<Int> = []
    @Published private(set) var boardStrikeLineIndexes: Set<Int> = []
    @Published private(set) var boardEmphasisTerms: [String] = []
    @Published private(set) var boardSnapshots: [BoardSnapshot] = []
    @Published var showBoardHistory: Bool = false
    @Published var status: OrbStatus = .idle
    @Published var pulse: CGFloat = 0

    // Voice-first reply controls
    @Published var voiceReplyMode: VoiceReplyMode = .autoHandsFree
    @Published var showTypingFallback: Bool = false
    @Published var answerText = ""
    @Published var awaiting = false
    @Published var showingPrerequisiteCard = false
    @Published var isHoldingThought = false
    @Published var silenceCountdownProgress: Double = 0
    @Published private(set) var revealedClueCount: Int = 0
    @Published private(set) var activeClueText: String = ""

    // Selected items in specialized modules
    @Published var selectedNodeID: String = ""
    @Published var activeNodeQuizID: String? = nil
    @Published var activeDueWrongQuestionID: String? = nil
    @Published var activeVocabQuizID: String? = nil
    @Published private(set) var attemptedWrongQuestionIDs: Set<String> = []
    /// Contract v2 telemetry the tutor needs to avoid re-probing solved concepts.
    @Published private(set) var recentPartialHits: [String] = []
    @Published private(set) var recentMissingConcepts: [String] = []
    @Published private(set) var hitHintRungs: Int = 0
    @Published var customQuestionPrompt: String = ""
    @Published var customExpectedKeywords: [String] = []
    @Published var customRightResponse: String = ""
    @Published var customWrongResponse: String = ""
    @Published var customSampleAnswers: [String] = []
    @Published var bilingualMode: Bool = true

    // Sheets & popovers
    @Published var showingModulePicker = false
    @Published var showingNewCourseSheet = false
    @Published var showingVoiceSettings = false
    @Published var showingProsodyPopover = false
    @Published var showingTopRightProsodyPopover = false
    @Published var showingCourseSetup = false
    @Published var showingAIOnboarding = false
    @Published var cloudSyncStatusText = ""
    @Published var isSyncingState = false
    private var stateSyncVersion: Int = 0
    private static let aiOnboardingSeenKey = "TutorVoice.hasDismissedAIOnboarding"

    // Material-first flow: no lesson content loads before the user picks materials & a start point
    var materialsByCourse: [String: [PreparedCourseMaterial]] = [:]
    @Published var courseMaterials: [PreparedCourseMaterial] = []
    @Published var selectedChapterIndex = 0
    @Published var selectedSectionIndex = 0
    @Published var startFromBeginning = true

    var isCourseReady: Bool { !courseMaterials.isEmpty }
    var materialChapters: [PreparedChapter] { courseMaterials.flatMap { $0.chapters } }

    @Published var toast = ""
    @Published var voiceSettings: VoiceSettings
    @Published var voiceBusy = false
    @Published var voiceError = ""
    @Published var isRemoteAgentReachable = false
    @Published var remoteAgentStatusText = "未连接"

    // Native Built-in Markdown Notes & Interactive Relationship Graph state
    @Published var obsidianVaultPath: String = ObsidianVaultService.defaultVaultPath()
    @Published var graphSnapshot: ObsidianGraphSnapshot = ObsidianGraphSnapshot(
        nodes: [],
        edges: [],
        vaultRootPath: "",
        scannedMarkdownCount: 0,
        totalWikiLinkCount: 0
    )
    @Published var globalGraphSnapshot: ObsidianGraphSnapshot = ObsidianGraphSnapshot(
        nodes: [],
        edges: [],
        vaultRootPath: "",
        scannedMarkdownCount: 0,
        totalWikiLinkCount: 0
    )
    @Published var lastObsidianSyncResult: ObsidianSyncResult? = nil
    @Published var builtInNotes: [BuiltInStudyNote] = []
    @Published var allCoursesNotes: [BuiltInStudyNote] = []
    @Published var noteScopeAllCourses: Bool = false
    @Published var selectedBuiltInNoteID: String = ""
    @Published var isEditingBuiltInNote: Bool = false
    @Published var builtInNoteDraftTitle: String = ""
    @Published var builtInNoteDraftContent: String = ""
    private var pendingResumeAfterR1Index: Int? = nil
    private var pendingDueReviewPrefixCount: Int = 0
    @Published private(set) var sharedWorkbenchContext: String = ""
    @Published var lastSandboxResult: VerificationSandboxResult? = nil
    @Published var lastSandboxPrediction: String = ""
    @Published private(set) var planVerifyPredictionsByStep: [Int: [String]] = [:]

    var displayedNotes: [BuiltInStudyNote] {
        noteScopeAllCourses ? allCoursesNotes : builtInNotes
    }

    var activeBuiltInNote: BuiltInStudyNote? {
        displayedNotes.first(where: { $0.id == selectedBuiltInNoteID })
            ?? builtInNotes.first(where: { $0.id == selectedBuiltInNoteID })
            ?? displayedNotes.first
            ?? builtInNotes.first
    }

    let speechInput = SpeechInputManager()
    let musicSynth = MusicSynthPlayer.shared
    let runtime = TutorRuntime.scripted()

    private let persistenceEnabled: Bool
    private let builtInCourseIDs = Set(BuiltInCourses.all().map { $0.id })
    private let breezeVoice = BreezeVoice()
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var tick: CGFloat = 0
    private var finishWork: DispatchWorkItem?
    private var pendingSpeechDelayWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var answerRequestGeneration = 0
    private var bufferedThoughtTranscript = ""
    private var spaceStartedRecording = false
    private var spacePressedAt: Date?
    private var boardRevealWork: DispatchWorkItem?
    private var isPublishingSteppedBoard = false
    private var pendingRevealPlan: [Int] = []
    private var revealPlanCursor = 0

    /// One snapshot of the chalkboard for a single teaching step, so post-class reports
    /// keep the whole derivation chain instead of only the final board.
    struct BoardSnapshot: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var lines: [String]
        var capturedAt: Date = Date()
    }

    var currentCourse: SubjectCourse {
        get { courses[min(max(0, currentCourseIndex), max(0, courses.count - 1))] }
        set {
            guard courses.indices.contains(currentCourseIndex) else { return }
            courses[currentCourseIndex] = newValue
            persistState()
        }
    }

    @Published private(set) var dialogueByCourse: [String: [DialogueEntry]] = [:]
    /// Cross-session error-gene counters: course → errorType → count.
    @Published private(set) var errorGeneByCourse: [String: [String: Int]] = [:]
    @Published var currentQuestionAttemptCount: Int = 0
    private var activeQuestionKey: String = ""

    // Live classroom feedback surfaced to the UI (instant reaction like a human tutor)
    @Published private(set) var lastTurnFeedback: TurnFeedback?
    @Published private(set) var isThinking = false
    @Published private(set) var lastSessionSummary: SessionSummary?
    @Published private(set) var recentlyLitNodeIDs: Set<String> = []
    private var sessionGradedTurns = 0
    private var sessionCorrectTurns = 0
    private var sessionLitNodeIDs: Set<String> = []

    /// Active course's 1-on-1 Socratic dialogue transcript (auto-isolated per course).
    var sessionMessages: [DialogueEntry] {
        dialogueByCourse[currentCourse.id] ?? []
    }

    var currentSteps: [LessonStep] { currentCourse.steps }
    var current: LessonStep {
        let steps = currentSteps
        guard !steps.isEmpty else {
            return LessonStep(
                id: 0, phase: "准备", speech: "", analogySpeech: "", prerequisiteTitle: "",
                prerequisiteSpeech: "", caption: "", board: [], mode: "speak",
                expectedKeywords: [], sampleVoiceAnswers: [], rightResponse: "", wrongResponse: ""
            )
        }
        return steps[min(max(0, stepIndex), steps.count - 1)]
    }

    var progress: Double {
        let count = max(1, currentSteps.count)
        return Double(min(stepIndex + 1, count)) / Double(count)
    }

    var enabledModules: [LearningModule] {
        let courseID = currentCourse.id
        if let saved = enabledModulesByCourse[courseID], !saved.isEmpty {
            return saved
        }
        return currentCourse.category.defaultModules
    }

    var builtInCourseEntries: [(index: Int, course: SubjectCourse)] {
        courses.enumerated().compactMap { idx, course in
            builtInCourseIDs.contains(course.id) ? (idx, course) : nil
        }
    }

    var customCourseEntries: [(index: Int, course: SubjectCourse)] {
        courses.enumerated().compactMap { idx, course in
            builtInCourseIDs.contains(course.id) ? nil : (idx, course)
        }
    }

    init(persistenceEnabled: Bool = true) {
        self.persistenceEnabled = persistenceEnabled
        self.voiceSettings = persistenceEnabled ? VoiceSettingsStore.load() : VoiceSettings()
        super.init()

        var initialCourses = BuiltInCourses.all()
        var initialEnabled: [String: [LearningModule]] = [:]
        for c in initialCourses {
            initialEnabled[c.id] = c.category.defaultModules
        }
        var loadedMaterials = persistenceEnabled ? MaterialStore.load() : [:]

        var migratedLegacyVault = false
        if persistenceEnabled, let saved = PlatformStateStore.load() {
            voiceReplyMode = saved.voiceReplyMode
            if let savedVault = saved.obsidianVaultPath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !savedVault.isEmpty {
                if ObsidianVaultService.isLegacyExternalObsidianPath(savedVault) {
                    obsidianVaultPath = ObsidianVaultService.defaultVaultPath()
                    migratedLegacyVault = true
                } else {
                    obsidianVaultPath = savedVault
                }
            }
            let migrated = Self.migrateLegacyCourses(
                saved: saved,
                savedMaterials: loadedMaterials,
                builtInCourses: initialCourses
            )
            loadedMaterials = migrated.materialsByCourse
            for custom in migrated.customCourses {
                if !initialCourses.contains(where: { $0.id == custom.id }) {
                    initialCourses.append(custom)
                }
            }
            for (k, v) in migrated.enabledModulesByCourse where !v.isEmpty {
                initialEnabled[k] = v
            }
            for idx in initialCourses.indices {
                let cid = initialCourses[idx].id
                if let progress = migrated.progressByCourse[cid] {
                    Self.applyProgress(progress, to: &initialCourses[idx])
                }
            }
            self.courses = initialCourses
            self.enabledModulesByCourse = initialEnabled
            self.materialsByCourse = loadedMaterials
            // Contract v3 · restore cross-session memory (dialogue + error genes).
            self.dialogueByCourse = saved.dialogueByCourse.mapValues { entries in
                entries.compactMap { entry in
                    let role = entry.role
                    let content = entry.content
                    guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    return DialogueEntry(role: role, content: content)
                }
            }
            self.errorGeneByCourse = saved.errorGeneByCourse
            self.stateSyncVersion = saved.stateSyncVersion
            if let idx = initialCourses.firstIndex(where: { $0.id == migrated.selectedCourseID }) {
                self.currentCourseIndex = idx
            }
            if migrated.didMigrate || migratedLegacyVault {
                MaterialStore.save(loadedMaterials)
                persistState()
            }
        } else {
            self.courses = initialCourses
            self.enabledModulesByCourse = initialEnabled
            self.materialsByCourse = loadedMaterials
        }

        syncCourseInitialView()
        showingCourseSetup = !isCourseReady
        if persistenceEnabled {
            VoiceSettingsStore.save(voiceSettings)
            if voiceSettings.lessonProviderMode == .remoteAgent {
                refreshRemoteAgentStatus(activeVerify: false)
            }
            if !showingCourseSetup {
                presentAIOnboardingIfNeeded()
            }
        }

        breezeVoice.$lastError
            .filter { !$0.isEmpty }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                self?.voiceError = message
                self?.toast("语音提示：\(message.prefix(60))")
            }
            .store(in: &cancellables)

        speechInput.$liveTranscript
            .receive(on: DispatchQueue.main)
            .sink { [weak self] text in
                guard let self, !text.isEmpty else { return }
                let combined: String
                if self.bufferedThoughtTranscript.isEmpty {
                    combined = text
                } else if text.hasPrefix(self.bufferedThoughtTranscript) {
                    combined = text
                } else {
                    combined = "\(self.bufferedThoughtTranscript) \(text)"
                }
                self.answerText = combined
            }
            .store(in: &cancellables)

        speechInput.$silenceProgress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] progress in
                guard let self else { return }
                self.silenceCountdownProgress = progress
            }
            .store(in: &cancellables)

        speechInput.$isHoldingThought
            .receive(on: DispatchQueue.main)
            .sink { [weak self] holding in
                guard let self else { return }
                if self.isHoldingThought != holding {
                    self.isHoldingThought = holding
                }
            }
            .store(in: &cancellables)

        speechInput.$audioLevel
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level in
                guard let self, self.status == .listening, self.speechInput.isRecording else { return }
                self.pulse = level
            }
            .store(in: &cancellables)

        speechInput.onAutoSubmit = { [weak self] recognizedText in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let trimmed = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let isSingleChoice = ["a", "b", "c", "d"].contains(trimmed.lowercased())
                // Filter brief ambient fillers / single-char acoustic pops so pauses don't misfire
                let fillerSet: Set<String> = ["嗯", "啊", "呃", "哦", "uh", "um", "ah"]
                if !isSingleChoice && (trimmed.count < 2 || fillerSet.contains(trimmed.lowercased())) {
                    self.stateText = "我在听，请继续补充你的想法…"
                    self.silenceCountdownProgress = 0
                    self.syncSpeechContextualStrings()
                    self.speechInput.startListening(localeIdentifier: self.currentCourse.speechLocale, autoSubmitOnSilence: true)
                    return
                }
                if self.isHoldingThought {
                    self.bufferedThoughtTranscript = self.mergeTranscript(self.bufferedThoughtTranscript, with: trimmed)
                    self.answerText = self.bufferedThoughtTranscript
                    self.silenceCountdownProgress = 0
                    self.stateText = "思考缓冲中 · 已暂存你的思路，随时继续说或点发送"
                    if self.awaiting && self.voiceReplyMode == .autoHandsFree {
                        self.syncSpeechContextualStrings()
                        self.speechInput.startListening(localeIdentifier: self.currentCourse.speechLocale, autoSubmitOnSilence: true)
                        self.speechInput.setThoughtHold(true)
                    }
                    return
                }
                let finalSubmission = self.mergeTranscript(self.bufferedThoughtTranscript, with: trimmed)
                self.bufferedThoughtTranscript = ""
                self.silenceCountdownProgress = 0
                self.answerText = finalSubmission
                self.submitAnswer()
            }
        }

        speechInput.onBargeIn = { [weak self] utterance in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.status == .speaking || self.voiceBusy else { return }
                self.bargeInByVoice(utterance: utterance)
            }
        }
    }

    // MARK: - Progress Serialization Helpers

    private static func collectNodeMasteries(_ node: KnowledgeNode, into map: inout [String: MasteryState]) {
        map[node.id] = node.mastery
        for child in node.children {
            collectNodeMasteries(child, into: &map)
        }
    }

    private static func applyNodeMasteries(_ map: [String: MasteryState], to node: inout KnowledgeNode) {
        if let savedState = map[node.id] {
            node.mastery = savedState
        }
        for i in node.children.indices {
            applyNodeMasteries(map, to: &node.children[i])
        }
    }

    private static func collectNodeSchedules(_ node: KnowledgeNode, into map: inout [String: PersistedNodeSchedule]) {
        if node.dueAt != nil || node.reviewStreak > 0 || node.reviewIntervalDays > 1 || node.mastery != .unlearned {
            map[node.id] = PersistedNodeSchedule(
                dueAt: node.dueAt,
                reviewStreak: node.reviewStreak,
                reviewIntervalDays: node.reviewIntervalDays,
                lastReviewedAt: node.dueAt != nil ? Date() : nil
            )
        }
        for child in node.children {
            collectNodeSchedules(child, into: &map)
        }
    }

    private static func applyNodeSchedules(_ map: [String: PersistedNodeSchedule], to node: inout KnowledgeNode) {
        if let saved = map[node.id] {
            node.dueAt = saved.dueAt
            node.reviewStreak = saved.reviewStreak
            node.reviewIntervalDays = max(1, saved.reviewIntervalDays)
        }
        for i in node.children.indices {
            applyNodeSchedules(map, to: &node.children[i])
        }
    }

    private static func applyProgress(_ progress: PersistedCourseProgress, to course: inout SubjectCourse) {
        if !progress.masteryByNodeID.isEmpty {
            applyNodeMasteries(progress.masteryByNodeID, to: &course.knowledgeRoot)
        }
        if let scheduleMap = progress.nodeScheduleByID, !scheduleMap.isEmpty {
            applyNodeSchedules(scheduleMap, to: &course.knowledgeRoot)
        }
        if let savedWrong = progress.wrongQuestions, !savedWrong.isEmpty {
            course.wrongQuestions = savedWrong
        }
        if !progress.vocabMasteredIDs.isEmpty {
            let masteredSet = Set(progress.vocabMasteredIDs)
            for i in course.vocabItems.indices {
                course.vocabItems[i].mastered = masteredSet.contains(course.vocabItems[i].id)
            }
        }
        for res in progress.importedResources where !course.resources.contains(where: { $0.name == res.name }) {
            course.resources.append(res)
        }
    }

    private static func extractProgress(from course: SubjectCourse) -> PersistedCourseProgress {
        var masteryMap: [String: MasteryState] = [:]
        collectNodeMasteries(course.knowledgeRoot, into: &masteryMap)
        var scheduleMap: [String: PersistedNodeSchedule] = [:]
        collectNodeSchedules(course.knowledgeRoot, into: &scheduleMap)
        let masteredVocab = course.vocabItems.filter(\.mastered).map(\.id)
        let imported = course.resources.filter { $0.kind == "预置/本地资料" }
        return PersistedCourseProgress(
            masteryByNodeID: masteryMap,
            wrongQuestions: course.wrongQuestions,
            vocabMasteredIDs: masteredVocab,
            importedResources: imported,
            nodeScheduleByID: scheduleMap.isEmpty ? nil : scheduleMap
        )
    }

    // MARK: - Lifecycle & Quiz State Isolation

    private func cancelPendingInteractions() {
        isThinking = false
        isHoldingThought = false
        silenceCountdownProgress = 0
        finishWork?.cancel()
        finishWork = nil
        pendingSpeechDelayWork?.cancel()
        pendingSpeechDelayWork = nil
        answerRequestGeneration += 1
        speechInput.endBargeInMonitor()
        stopSpeaking()
        speechInput.stopListening()
        musicSynth.stopMelody()
    }

    private func clearCustomQuizState() {
        activeNodeQuizID = nil
        activeDueWrongQuestionID = nil
        activeVocabQuizID = nil
        customQuestionPrompt = ""
        customExpectedKeywords = []
        customRightResponse = ""
        customWrongResponse = ""
        customSampleAnswers = []
        clearGraduatedClues()
    }

    private func clearGraduatedClues() {
        revealedClueCount = 0
        activeClueText = ""
    }

    private func resetTurnTelemetry() {
        recentPartialHits = []
        recentMissingConcepts = []
        hitHintRungs = 0
    }

    // MARK: - Chalkboard: incremental reveal, emphasis, strike-through & history

    var revealedBoardLines: [String] {
        guard boardRevealCount < currentBoard.count else { return currentBoard }
        return Array(currentBoard.prefix(max(0, boardRevealCount)))
    }

    var hiddenBoardLineCount: Int {
        max(0, currentBoard.count - boardRevealCount)
    }

    func isBoardLineHighlighted(_ index: Int) -> Bool {
        boardHighlightLineIndexes.contains(index)
    }

    func isBoardLineStruck(_ index: Int) -> Bool {
        boardStrikeLineIndexes.contains(index)
    }

    /// Publishes a board update. `revealIndex` follows contract v3: it is the number of
    /// already-revealed lines (1 = first line visible), never a zero-based index.
    func publishBoard(
        lines: [String],
        revealIndex: Int? = nil,
        highlight: [Int] = [],
        strike: [Int] = [],
        emphasis: [String] = [],
        snapshotTitle: String? = nil,
        scheduleReveal: Bool = true,
        preserveMinReveal: Int? = nil
    ) {
        boardRevealWork?.cancel()
        boardRevealWork = nil
        isPublishingSteppedBoard = true
        currentBoard = lines
        isPublishingSteppedBoard = false
        boardHighlightLineIndexes = Set(highlight.filter { lines.indices.contains($0) })
        boardStrikeLineIndexes = Set(strike.filter { lines.indices.contains($0) })
        boardEmphasisTerms = emphasis.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard !lines.isEmpty else {
            boardRevealCount = 0
            if let snapshotTitle {
                captureBoardSnapshot(title: snapshotTitle)
            }
            return
        }

        let requestedInitial: Int
        if let revealIndex, revealIndex > 0 {
            // Contract v3: `revealIndex` = already-revealed line count (no +1 here).
            requestedInitial = min(lines.count, max(1, revealIndex))
        } else {
            requestedInitial = lines.count
        }
        let initialReveal = max(requestedInitial, min(lines.count, preserveMinReveal ?? 0))

        if !scheduleReveal || initialReveal >= lines.count {
            boardRevealCount = initialReveal
        } else {
            // Non-streaming explain (or post-SSE convergence with remaining hidden lines):
            // reveal progressively until every line on this board is visible, never stalling at line 1.
            boardRevealCount = initialReveal
            revealBoardLinesStepwise(upTo: lines.count)
        }

        if let snapshotTitle {
            captureBoardSnapshot(title: snapshotTitle)
        }
    }

    /// Registers the turn's `revealPlan` (a cadence of already-revealed line counts) so each
    /// arriving speech clause advances the board exactly as the tutor planned to write it.
    func registerRevealPlan(_ plan: [Int], totalLines: Int) {
        let clamped = plan.map { min(max(1, $0), max(1, totalLines)) }.sorted()
        pendingRevealPlan = clamped
        revealPlanCursor = 0
    }

    /// Advances the chalkboard using the pending `revealPlan` when present, otherwise +1 line.
    func advanceBoardRevealAlongPlan() {
        if revealPlanCursor < pendingRevealPlan.count {
            let target = pendingRevealPlan[revealPlanCursor]
            revealPlanCursor += 1
            revealBoard(upTo: target)
        } else {
            advanceBoardReveal()
        }
    }

    private func revealBoard(upTo target: Int) {
        guard boardRevealCount < currentBoard.count else { return }
        boardRevealWork?.cancel()
        boardRevealWork = nil
        withAnimation(.easeOut(duration: 0.16)) {
            boardRevealCount = min(currentBoard.count, max(boardRevealCount, target))
        }
    }

    private func revealBoardLinesStepwise(upTo target: Int) {
        let boundedTarget = min(target, currentBoard.count)
        guard boardRevealCount < boundedTarget else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ceiling = min(boundedTarget, self.currentBoard.count)
                guard self.boardRevealCount < ceiling else { return }
                var nextReveal = self.boardRevealCount + 1
                if self.revealPlanCursor < self.pendingRevealPlan.count {
                    let planned = self.pendingRevealPlan[self.revealPlanCursor]
                    self.revealPlanCursor += 1
                    nextReveal = max(nextReveal, planned)
                }
                withAnimation(.easeOut(duration: 0.16)) {
                    self.boardRevealCount = min(ceiling, nextReveal)
                }
                self.revealBoardLinesStepwise(upTo: ceiling)
            }
        }
        boardRevealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    /// Lets the streaming TTS pipeline nudge the board forward as each spoken clause lands.
    func advanceBoardReveal(by delta: Int = 1) {
        guard boardRevealCount < currentBoard.count else { return }
        boardRevealWork?.cancel()
        boardRevealWork = nil
        withAnimation(.easeOut(duration: 0.16)) {
            boardRevealCount = min(currentBoard.count, boardRevealCount + max(1, delta))
        }
    }

    func revealEntireBoard() {
        boardRevealWork?.cancel()
        boardRevealWork = nil
        pendingRevealPlan = []
        revealPlanCursor = 0
        boardRevealCount = currentBoard.count
    }

    func captureBoardSnapshot(title: String, lines explicitLines: [String]? = nil) {
        let lines = explicitLines ?? currentBoard
        guard !lines.isEmpty else { return }
        if let last = boardSnapshots.last, last.lines == lines { return }
        boardSnapshots.append(BoardSnapshot(title: title, lines: lines))
        if boardSnapshots.count > 40 {
            boardSnapshots.removeFirst(boardSnapshots.count - 40)
        }
    }

    func clearBoardHistory() {
        boardSnapshots.removeAll()
        showBoardHistory = false
    }

    /// Student taps any chalkboard line and says "I didn't get this step" — the tutor
    /// re-explains that specific line, records it in the transcript and hands the mic back.
    func askAboutBoardLine(_ index: Int) {
        guard currentBoard.indices.contains(index) else { return }
        let line = currentBoard[index].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        cancelPendingInteractions()
        started = true
        recordDialogue(role: "student", content: "老师，这一步我没懂：\(line)")
        let keywords = activeExpectedKeywords
        let anchor = keywords.first.map { "「\($0)」" } ?? "这一步的前提条件"
        let speech = "没关系，我们从第 \(index + 1) 行倒回去看：\(line)。这一步真正起作用的是 \(anchor)——你先用自己的话说说，它为什么会推导出下一行？"
        speakTutorExplanation(
            speech: speech,
            board: currentBoard,
            phaseTitle: "board-step-\(index + 1)",
            doneStateText: "已单独拆解第 \(index + 1) 行",
            askFollowUp: true
        )
    }

    func syncCourseInitialView() {
        cancelPendingInteractions()
        musicSynth.stopMetronome()
        started = false
        awaiting = false
        stepIndex = 0
        showingPrerequisiteCard = false
        clearCustomQuizState()
        lastTurnFeedback = nil
        lastSessionSummary = nil
        recentlyLitNodeIDs = []
        sessionGradedTurns = 0
        sessionCorrectTurns = 0
        sessionLitNodeIDs = []
        lastSandboxResult = nil
        lastSandboxPrediction = ""
        sharedWorkbenchContext = ""
        courseMaterials = materialsByCourse[currentCourse.id] ?? []
        selectedChapterIndex = 0
        selectedSectionIndex = 0
        startFromBeginning = true
        if isCourseReady {
            activeModule = enabledModules.contains(.knowledgeMap) ? .knowledgeMap : (enabledModules.first ?? .current)
            spokenText = ""
            caption = "资料已就绪：\(courseMaterials.count) 份资料，共 \(materialChapters.count) 章。请选择从哪章哪节开始，或点 ▶ 从头开讲。"
            currentBoard = [
                "📚 开课准备台 · \(currentCourse.name)",
                "已预备资料：\(courseMaterials.map { $0.name }.joined(separator: "、"))",
                "共 \(materialChapters.count) 章 / \(materialChapters.reduce(0) { $0 + $1.sections.count }) 节",
                "提示：老师不会自动开讲，等你选定起点。"
            ]
            stateText = "资料已导入 · 等待你选择开课起点"
        } else {
            activeModule = .files
            spokenText = ""
            caption = "《\(currentCourse.name)》还没有任何学习资料。老师不会凭空开讲：请先从预置资料库选择，或导入本地讲义。"
            currentBoard = [
                "📚 开课准备台 · \(currentCourse.name)",
                "当前状态：未加载任何教学内容",
                "① 从预置资料库选择（四级词汇 / 纽约时报 / 乐理 / 民法典…）",
                "② 或导入本地 .md / .txt / .pdf / 代码文件自动解析章节",
                "③ 选好「从头开始」或「自定义从某章某节开始」后再开课"
            ]
            stateText = "等待导入资料 · 暂不加载课程内容"
        }
        selectedNodeID = currentCourse.knowledgeRoot.id
        isEditingBuiltInNote = false
        selectedBuiltInNoteID = ""
        if !enabledModules.contains(activeModule) {
            activeModule = enabledModules.first ?? .current
        }
        refreshObsidianGraph()
    }

    func selectCourse(at index: Int) {
        guard courses.indices.contains(index) else { return }
        currentCourseIndex = index
        syncCourseInitialView()
        persistState()
        showingCourseSetup = !isCourseReady
        toast(isCourseReady ? "已切换学科：\(currentCourse.name)" : "已切换学科：\(currentCourse.name)（请先选择学习资料）")
    }

    func addPreparedMaterial(_ pack: PreparedMaterialPack) {
        let content = PreparedMaterialLibrary.markdownContent(for: pack)
        let material = PreparedCourseMaterial(
            name: "\(pack.title).md",
            content: content,
            chapters: pack.chapters
        )
        appendMaterial(material, toastText: "已预备《\(pack.title)》· 共 \(pack.chapters.count) 章（含因果脉络与 [[WikiLink]]），等待你选起点")
    }

    func appendMaterial(_ material: PreparedCourseMaterial, toastText: String) {
        var updated = courseMaterials
        updated.removeAll { $0.name == material.name }
        updated.append(material)
        courseMaterials = updated
        materialsByCourse[currentCourse.id] = updated
        if persistenceEnabled {
            MaterialStore.save(materialsByCourse)
        }

        var course = currentCourse
        let branchTitle = "📄 \((material.name as NSString).deletingPathExtension)"
        course.knowledgeRoot.children.removeAll { $0.title == branchTitle }
        course.knowledgeRoot.children.append(
            MaterialKnowledgeParser.parseMaterialTree(fileName: material.name, chapters: material.chapters)
        )
        if !course.resources.contains(where: { $0.name == material.name }) {
            course.resources.append(ResourceItem(
                name: material.name,
                kind: "预置/本地资料",
                note: "资料先行 · 已解析 \(material.chapters.count) 章",
                extractedSummary: "共 \(material.chapters.reduce(0) { $0 + $1.sections.count }) 节，可选任意章/节作为开课起点"
            ))
        }
        currentCourse = course
        if !enabledModules.contains(.knowledgeMap) { toggleModule(.knowledgeMap) }
        activeModule = .knowledgeMap
        refreshObsidianGraph()
        toast(toastText)
    }

    func removeMaterial(named name: String) {
        courseMaterials.removeAll { $0.name == name }
        materialsByCourse[currentCourse.id] = courseMaterials
        if persistenceEnabled {
            MaterialStore.save(materialsByCourse)
        }
        var course = currentCourse
        let baseTitle = (name as NSString).deletingPathExtension
        let hasSiblingSameStem = courseMaterials.contains { ($0.name as NSString).deletingPathExtension == baseTitle }
        if !hasSiblingSameStem {
            course.knowledgeRoot.children.removeAll { $0.title == "📄 \(baseTitle)" }
        }
        course.resources.removeAll { $0.name == name }
        currentCourse = course
        selectedChapterIndex = 0
        selectedSectionIndex = 0
        startFromBeginning = true
        if courseMaterials.isEmpty {
            syncCourseInitialView()
        } else {
            refreshObsidianGraph()
        }
        toast("已移除《\(name)》")
    }

    func chooseStart(chapterIndex: Int, sectionIndex: Int) {
        guard materialChapters.indices.contains(chapterIndex) else { return }
        selectedChapterIndex = chapterIndex
        let sections = materialChapters[chapterIndex].sections
        selectedSectionIndex = min(max(0, sectionIndex), max(0, sections.count - 1))
        startFromBeginning = false
        let flatIndex = materialChapters.prefix(chapterIndex).reduce(0) { $0 + $1.sections.count } + selectedSectionIndex
        stepIndex = 0
        started = false
        stateText = "起点已选：第 \(chapterIndex + 1) 章 / 第 \(selectedSectionIndex + 1) 节（共 \(flatIndex + 1) 节）"
        toast("将从「\(materialChapters[chapterIndex].sections[selectedSectionIndex])」开讲")
    }

    func chooseStartFromBeginning() {
        startFromBeginning = true
        selectedChapterIndex = 0
        selectedSectionIndex = 0
        stateText = "起点已选：从头开始"
        toast("将从第 1 章第 1 节从头开讲")
    }

    func toggleModule(_ module: LearningModule) {
        let courseID = currentCourse.id
        var list = enabledModules
        if let idx = list.firstIndex(of: module) {
            guard list.count > 1 else {
                toast("至少保留一个功能模块")
                return
            }
            list.remove(at: idx)
        } else {
            list.append(module)
            list.sort {
                (LearningModule.allCases.firstIndex(of: $0) ?? Int.max) <
                (LearningModule.allCases.firstIndex(of: $1) ?? Int.max)
            }
        }
        enabledModulesByCourse[courseID] = list
        if !list.contains(activeModule) {
            activeModule = list.first ?? .current
        }
        persistState()
    }

    func resetDefaultModules() {
        let courseID = currentCourse.id
        let defaults = currentCourse.category.defaultModules
        enabledModulesByCourse[courseID] = defaults
        if !defaults.contains(activeModule) {
            activeModule = defaults.first ?? .current
        }
        persistState()
        toast("已恢复《\(currentCourse.category.rawValue)》默认模块组合")
    }

    func setVoiceReplyMode(_ mode: VoiceReplyMode) {
        voiceReplyMode = mode
        persistState()
        if status == .listening && awaiting {
            if mode == .autoHandsFree {
                speechInput.startListening(localeIdentifier: currentCourse.speechLocale, autoSubmitOnSilence: true)
            } else {
                speechInput.stopListening()
            }
        }
        toast("语音回复模式已切换为：\(mode.shortName)")
    }

    func createCustomCourse(name: String, category: SubjectCategory, topic: String, keyPointsRaw: String, selectedModules: [LearningModule]) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            toast("请输入学科或课程名称")
            return
        }
        let finalTopic = cleanTopic.isEmpty ? "核心知识点梳理与实战" : cleanTopic
        let newCourse = BuiltInCourses.makeCustomCourse(name: cleanName, category: category, topic: finalTopic, keyPointsRaw: keyPointsRaw)

        let points = keyPointsRaw
            .split { $0 == "," || $0 == "，" || $0 == "、" || $0 == "\n" || $0 == "；" }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let seedSections = points.isEmpty ? ["\(finalTopic) · 核心原理", "\(finalTopic) · 边界与反例"] : points
        let seedChapter = PreparedChapter(
            id: UUID().uuidString,
            title: finalTopic,
            sections: seedSections,
            summary: "自定义课程大纲 · 共 \(seedSections.count) 节"
        )
        let seedMaterial = PreparedCourseMaterial(
            name: "\(cleanName)-大纲.md",
            content: PreparedMaterialLibrary.markdownContent(
                title: cleanName,
                category: category,
                subtitle: finalTopic,
                chapters: [seedChapter]
            ),
            chapters: [seedChapter]
        )

        courses.append(newCourse)
        let mods = selectedModules.isEmpty ? category.defaultModules : selectedModules
        enabledModulesByCourse[newCourse.id] = mods
        materialsByCourse[newCourse.id] = [seedMaterial]
        if persistenceEnabled {
            MaterialStore.save(materialsByCourse)
        }
        currentCourseIndex = courses.count - 1
        syncCourseInitialView()
        showingCourseSetup = false
        activeModule = mods.first ?? .current
        persistState()
        toast("已创建《\(cleanName)》并生成可视化知识导图")
    }

    func deleteCustomCourse(id: String) {
        guard !builtInCourseIDs.contains(id),
              let removeIdx = courses.firstIndex(where: { $0.id == id }) else {
            return
        }
        let deletedName = courses[removeIdx].name
        let deletingCurrent = (removeIdx == currentCourseIndex)
        let currentID = currentCourse.id
        courses.remove(at: removeIdx)
        enabledModulesByCourse.removeValue(forKey: id)
        materialsByCourse.removeValue(forKey: id)
        if persistenceEnabled {
            MaterialStore.save(materialsByCourse)
        }
        if deletingCurrent {
            currentCourseIndex = min(removeIdx, max(0, courses.count - 1))
            syncCourseInitialView()
            showingCourseSetup = !isCourseReady
        } else if let newIdx = courses.firstIndex(where: { $0.id == currentID }) {
            currentCourseIndex = newIdx
        }
        persistState()
        toast("已删除自定义课程《\(deletedName)》")
    }

    struct MigratedPlatformState {
        var customCourses: [SubjectCourse]
        var enabledModulesByCourse: [String: [LearningModule]]
        var progressByCourse: [String: PersistedCourseProgress]
        var materialsByCourse: [String: [PreparedCourseMaterial]]
        var selectedCourseID: String
        var didMigrate: Bool
    }

    static func migrateLegacyCourses(
        saved: PersistedPlatformState,
        savedMaterials: [String: [PreparedCourseMaterial]],
        builtInCourses: [SubjectCourse] = BuiltInCourses.all()
    ) -> MigratedPlatformState {
        let builtInIDs = Set(builtInCourses.map(\.id))
        let artBuiltIn = BuiltInCourses.artCourse()

        var seenCustomIDs = Set<String>()
        var keptCustomCourses: [SubjectCourse] = []
        var orphanArtClones: [SubjectCourse] = []
        var didMigrate = false

        for course in saved.customCourses {
            if builtInIDs.contains(course.id) {
                didMigrate = true
                continue
            }
            let isLegacyArtClone = course.id.hasPrefix("custom-")
                && course.name == artBuiltIn.name
                && course.subtitle == artBuiltIn.subtitle
            if isLegacyArtClone {
                orphanArtClones.append(course)
                didMigrate = true
                continue
            }
            if seenCustomIDs.insert(course.id).inserted {
                keptCustomCourses.append(course)
            } else {
                didMigrate = true
            }
        }

        var enabledMap = saved.enabledModulesByCourse
        var progressMap = saved.progressByCourse
        var materialsMap = savedMaterials
        var selectedID = saved.selectedCourseID

        if !orphanArtClones.isEmpty {
            let orphanIDs = Set(orphanArtClones.map(\.id))
            let preferredClone = orphanArtClones.first { $0.id == selectedID }
                ?? orphanArtClones.first { !(materialsMap[$0.id] ?? []).isEmpty }
                ?? orphanArtClones.last!

            if (materialsMap[artBuiltIn.id] ?? []).isEmpty {
                let candidateMaterials = materialsMap[preferredClone.id]
                    ?? orphanArtClones.compactMap { materialsMap[$0.id] }.first { !$0.isEmpty }
                if let candidateMaterials, !candidateMaterials.isEmpty {
                    materialsMap[artBuiltIn.id] = candidateMaterials
                }
            }
            if enabledMap[artBuiltIn.id] == nil, let cloneMods = enabledMap[preferredClone.id] {
                enabledMap[artBuiltIn.id] = cloneMods
            }
            if progressMap[artBuiltIn.id] == nil {
                var remappedMastery: [String: MasteryState] = [:]
                var cloneMasteryByTitle: [String: MasteryState] = [:]
                func collectByTitle(_ node: KnowledgeNode) {
                    cloneMasteryByTitle[node.title] = node.mastery
                    for child in node.children { collectByTitle(child) }
                }
                collectByTitle(preferredClone.knowledgeRoot)
                func mapBuiltInIDs(_ node: KnowledgeNode) {
                    if let m = cloneMasteryByTitle[node.title] {
                        remappedMastery[node.id] = m
                    }
                    for child in node.children { mapBuiltInIDs(child) }
                }
                mapBuiltInIDs(artBuiltIn.knowledgeRoot)
                let cloneProgress = progressMap[preferredClone.id]
                let imported = cloneProgress?.importedResources ?? preferredClone.resources.filter { $0.kind == "预置/本地资料" }
                let wrongs = cloneProgress?.wrongQuestions ?? (preferredClone.wrongQuestions.isEmpty ? nil : preferredClone.wrongQuestions)
                if !remappedMastery.isEmpty || wrongs != nil || !imported.isEmpty {
                    progressMap[artBuiltIn.id] = PersistedCourseProgress(
                        masteryByNodeID: remappedMastery,
                        wrongQuestions: wrongs,
                        vocabMasteredIDs: cloneProgress?.vocabMasteredIDs ?? [],
                        importedResources: imported
                    )
                }
            }
            if orphanIDs.contains(selectedID) {
                selectedID = artBuiltIn.id
            }
            for oid in orphanIDs {
                enabledMap.removeValue(forKey: oid)
                progressMap.removeValue(forKey: oid)
                materialsMap.removeValue(forKey: oid)
            }
        }

        return MigratedPlatformState(
            customCourses: keptCustomCourses,
            enabledModulesByCourse: enabledMap,
            progressByCourse: progressMap,
            materialsByCourse: materialsMap,
            selectedCourseID: selectedID,
            didMigrate: didMigrate
        )
    }

    func persistState() {
        guard persistenceEnabled else { return }
        let customList = courses.filter { !builtInCourseIDs.contains($0.id) }
        var progressMap: [String: PersistedCourseProgress] = [:]
        for course in courses {
            progressMap[course.id] = Self.extractProgress(from: course)
        }
        let state = PersistedPlatformState(
            selectedCourseID: currentCourse.id,
            voiceReplyMode: voiceReplyMode,
            enabledModulesByCourse: enabledModulesByCourse,
            customCourses: customList,
            progressByCourse: progressMap,
            obsidianVaultPath: obsidianVaultPath,
            dialogueByCourse: dialogueByCourse.mapValues { entries in
                entries.suffix(PersistedPlatformState.maxTranscriptsPerCourse).map {
                    TranscriptEntry(role: $0.role, content: $0.content)
                }
            },
            errorGeneByCourse: errorGeneByCourse,
            stateSyncVersion: stateSyncVersion
        )
        PlatformStateStore.save(state)
    }

    // MARK: - First-Launch AI Onboarding & Cloud State Sync

    var isDemoScriptCourseActive: Bool {
        let hasKey = !voiceSettings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !voiceSettings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if voiceSettings.lessonProviderMode == .scriptedOffline {
            return true
        }
        return voiceSettings.activeLLMProviderPreset.requiresAPIKey && !hasKey
    }

    func presentAIOnboardingIfNeeded() {
        guard persistenceEnabled else { return }
        guard voiceSettings.lessonProviderMode == .scriptedOffline else { return }
        let hasKey = !voiceSettings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !voiceSettings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !hasKey else { return }
        guard !UserDefaults.standard.bool(forKey: Self.aiOnboardingSeenKey) else { return }
        showingAIOnboarding = true
    }

    func dismissAIOnboarding() {
        if persistenceEnabled {
            UserDefaults.standard.set(true, forKey: Self.aiOnboardingSeenKey)
        }
        showingAIOnboarding = false
    }

    func syncStateUp() {
        guard !isSyncingState else { return }
        persistState()
        guard persistenceEnabled, let snapshot = PlatformStateStore.load() else {
            cloudSyncStatusText = "当前处于无持久化的预览模式"
            return
        }
        isSyncingState = true
        cloudSyncStatusText = "正在上传学习档案…"
        let endpoint = PlatformStateStore.defaultSyncEndpoint(settings: voiceSettings)
        PlatformStateStore.syncUp(snapshot, endpoint: endpoint, token: voiceSettings.sessionToken) { [weak self] outcome in
            guard let self else { return }
            self.isSyncingState = false
            switch outcome {
            case .created(let version), .uploaded(let version):
                self.stateSyncVersion = version
                self.cloudSyncStatusText = "云端同步成功（v\(version)）"
                self.toast("学习档案已同步至后端（v\(version)）")
            case .conflictResolved(let version):
                self.stateSyncVersion = version
                self.reloadSyncedSnapshotFromStore()
                self.cloudSyncStatusText = "检测到版本冲突，已采纳后端最新档案（v\(version)）"
                self.toast("检测到版本冲突 · 已自动合并云端最新进度 (v\(version))")
            case .downloaded(let version), .upToDate(let version):
                self.stateSyncVersion = version
                self.cloudSyncStatusText = "已是最新（v\(version)）"
            case .failed(let reason):
                self.cloudSyncStatusText = "同步失败：\(reason)"
                self.toast("学习档案同步失败：\(reason)")
            }
        }
    }

    func syncStateDown() {
        guard !isSyncingState else { return }
        guard persistenceEnabled, let snapshot = PlatformStateStore.load() else {
            cloudSyncStatusText = "当前处于无持久化的预览模式"
            return
        }
        isSyncingState = true
        cloudSyncStatusText = "正在从后端拉取档案…"
        let endpoint = PlatformStateStore.defaultSyncEndpoint(settings: voiceSettings)
        PlatformStateStore.syncDown(current: snapshot, endpoint: endpoint, token: voiceSettings.sessionToken) { [weak self] outcome in
            guard let self else { return }
            self.isSyncingState = false
            switch outcome {
            case .downloaded(let version):
                self.stateSyncVersion = version
                self.reloadSyncedSnapshotFromStore()
                self.cloudSyncStatusText = "已拉取后端最新档案（v\(version)）"
                self.toast("已从后端恢复学习进度（v\(version)）")
            case .upToDate(let version):
                self.stateSyncVersion = version
                self.cloudSyncStatusText = "本地已是最新（v\(version)）"
                self.toast("学习进度已是最新（v\(version)）")
            case .conflictResolved(let version), .created(let version), .uploaded(let version):
                self.stateSyncVersion = version
                self.cloudSyncStatusText = "已同步（v\(version)）"
            case .failed(let reason):
                self.cloudSyncStatusText = "拉取失败：\(reason)"
                self.toast("拉取云端档案失败：\(reason)")
            }
        }
    }

    private func reloadSyncedSnapshotFromStore() {
        guard persistenceEnabled, let saved = PlatformStateStore.load() else { return }
        self.stateSyncVersion = saved.stateSyncVersion
        self.voiceReplyMode = saved.voiceReplyMode
        self.dialogueByCourse = saved.dialogueByCourse.mapValues { entries in
            entries.compactMap { entry in
                let content = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !content.isEmpty else { return nil }
                return DialogueEntry(role: entry.role, content: content)
            }
        }
        self.errorGeneByCourse = saved.errorGeneByCourse
        for (k, v) in saved.enabledModulesByCourse where !v.isEmpty {
            enabledModulesByCourse[k] = v
        }
        for idx in courses.indices {
            let cid = courses[idx].id
            if let progress = saved.progressByCourse[cid] {
                Self.applyProgress(progress, to: &courses[idx])
            }
        }
        refreshObsidianGraph()
    }

    // MARK: - Lesson Flow & Socratic Live Actions

    func mainButton() {
        if !started {
            guard isCourseReady else {
                showingCourseSetup = true
                toast("请先选择或导入学习资料，再开始一对一上课")
                return
            }
            startLesson()
            return
        }
        if awaiting { repeatQuestion(); return }
        nextStep()
    }

    func startLesson(rebuildFromMaterials: Bool = true) {
        startLesson(rebuildFromMaterials: rebuildFromMaterials, forceAIPrep: false)
    }

    /// Contract v2 / Round 2: never silently overwrite a hand-authored teaching script.
    /// The material planner only runs when the course has no steps yet, or the user explicitly
    /// pressed "用 AI 重新备课".
    func startLesson(rebuildFromMaterials: Bool = true, forceAIPrep: Bool = false) {
        cancelPendingInteractions()
        clearCustomQuizState()
        resetTurnTelemetry()
        boardSnapshots.removeAll()
        lastSessionSummary = nil
        lastTurnFeedback = nil
        sessionGradedTurns = 0
        sessionCorrectTurns = 0
        sessionLitNodeIDs = []
        if rebuildFromMaterials || forceAIPrep {
            guard isCourseReady else {
                showingCourseSetup = true
                toast("还没有学习资料，先从预置资料库或本地文件选一份吧")
                return
            }
            let hasAuthoredSteps = !currentCourse.steps.isEmpty
            if forceAIPrep {
                buildStepsFromMaterials()
                toast("已用 AI 按资料重新备课 · 手写教学脚本已被替换")
            } else if !hasAuthoredSteps {
                buildStepsFromMaterials()
            }
        }
        let prioritized = runtime.curriculum.prioritizeDue(currentCourse.wrongQuestions, now: Date())
        if prioritized.map(\.id) != currentCourse.wrongQuestions.map(\.id) {
            var reordered = currentCourse
            reordered.wrongQuestions = prioritized
            currentCourse = reordered
        }
        pendingResumeAfterR1Index = nil
        // Round 2 / SRS: clear up to 3 due mistakes at the start of a lesson, not just one.
        let dueReviewSteps = SpacedRepetitionScheduler.makeR1ReviewSteps(
            from: prioritized,
            now: Date(),
            limit: 3
        )
        if let firstDueStep = dueReviewSteps.first {
            var updated = currentCourse
            let r1Phases = Set(dueReviewSteps.map(\.phase))
            let baseSteps = updated.steps.filter { !r1Phases.contains($0.phase) }
            updated.steps = dueReviewSteps + baseSteps.enumerated().map { idx, st in
                var copy = st
                copy.id = idx + 1
                return copy
            }
            currentCourse = updated
            activeDueWrongQuestionID = prioritized.first(where: { !$0.dismissed && $0.isDueForReview(at: Date()) })?.id
            stateText = dueReviewSteps.count > 1
                ? "R1 · 优先清 \(dueReviewSteps.count) 道到期错题"
                : "R1 · 优先清到期错题"
            _ = firstDueStep
        } else {
            activeDueWrongQuestionID = nil
        }

        // Round 3/4: besides due mistakes, re-surface one knowledge node whose review date arrived.
        var didInsertDueNodeReview = false
        if let dueNode = dueKnowledgeNodes.first {
            let nodeStep = SpacedRepetitionScheduler.makeNodeReviewStep(from: dueNode, stepID: -100)
            var updated = currentCourse
            let hasSamePhase = updated.steps.contains { $0.phase == nodeStep.phase }
            if !hasSamePhase {
                let insertIdx = activeDueWrongQuestionID == nil ? 0 : min(1, max(0, updated.steps.count))
                updated.steps.insert(nodeStep, at: insertIdx)
                currentCourse = updated
                didInsertDueNodeReview = true
            }
        }
        started = true
        let chapter = materialChapters.isEmpty ? 0 : min(max(0, selectedChapterIndex), materialChapters.count - 1)
        let section = materialChapters.isEmpty ? 0 : min(max(0, selectedSectionIndex), max(0, materialChapters[chapter].sections.count - 1))
        let chosenFlatIndex = materialChapters.prefix(chapter).reduce(0) { $0 + $1.sections.count } + section
        pendingDueReviewPrefixCount = dueReviewSteps.count + (didInsertDueNodeReview ? 1 : 0)
        pendingResumeAfterR1Index = nil
        if pendingDueReviewPrefixCount > 0 {
            stepIndex = 0
            if !startFromBeginning && !materialChapters.isEmpty {
                pendingResumeAfterR1Index = min(
                    max(pendingDueReviewPrefixCount, chosenFlatIndex + pendingDueReviewPrefixCount),
                    max(pendingDueReviewPrefixCount, currentSteps.count - 1)
                )
            }
        } else if startFromBeginning {
            stepIndex = 0
        } else {
            stepIndex = min(max(0, chosenFlatIndex), max(0, currentSteps.count - 1))
        }
        awaiting = false
        answerText = ""
        activeModule = enabledModules.contains(.current) ? .current : activeModule
        if activeDueWrongQuestionID != nil {
            stateText = "R1 · 优先清到期错题"
        } else if didInsertDueNodeReview {
            stateText = "R1 · 到期知识节点回访"
        } else {
            stateText = startFromBeginning ? "从头开讲 · 第 1 步" : "从第 \(selectedChapterIndex + 1) 章 / 第 \(selectedSectionIndex + 1) 节开讲"
        }
        showStep()
    }

    private static func derivedKeywords(for node: KnowledgeNode) -> [String] {
        let existing = node.expectedKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !existing.isEmpty {
            return existing
        }
        return derivedKeywords(fromTitle: node.title, summary: node.summary)
    }

    private static func derivedKeywords(fromTitle title: String, summary: String) -> [String] {
        let stopWords: Set<String> = ["概念", "机制", "原理", "问题", "定义", "总结", "要点", "核心", "方式", "步骤"]
        let rawPieces = "\(title) \(summary)"
            .components(separatedBy: CharacterSet(charactersIn: " ·、/：:，,。；;（）()[]【】\n\t"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && !stopWords.contains($0) }
        var seen = Set<String>()
        var result: [String] = []
        for piece in rawPieces {
            if seen.insert(piece.lowercased()).inserted {
                result.append(String(piece.prefix(16)))
                if result.count >= 3 { break }
            }
        }
        if result.isEmpty {
            let fallback = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return [fallback.isEmpty ? "核心概念" : fallback]
        }
        return result
    }

    func buildStepsFromMaterials() {
        let steps = runtime.planner.buildSteps(materials: courseMaterials)
        guard !steps.isEmpty else { return }
        var updated = currentCourse
        updated.steps = steps
        currentCourse = updated
    }

    /// Explicit "AI 备课" action from the course setup bench. Prefers `POST /v1/lesson/plan`
    /// and falls back to `buildStepsFromMaterials()` when the planning endpoint is unavailable.
    func reprepareLessonWithAI() {
        guard isCourseReady else {
            toast("请先选择或导入学习资料，再让 AI 备课")
            return
        }
        let hadAuthoredSteps = !currentCourse.steps.isEmpty
        let combinedTitle = courseMaterials.map(\.name).joined(separator: "、")
        let combinedContent = courseMaterials.map { "# \($0.name)\n\n\($0.content)" }.joined(separator: "\n\n")
        let chapters = materialChapters

        let canCallPlanner = persistenceEnabled
            || voiceSettings.lessonProviderMode == .remoteAgent
            || !voiceSettings.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if canCallPlanner {
            isThinking = true
            stateText = "AI 正在按资料重新编排课程步骤…"
            requestAndApplyLessonPlan(
                fileName: combinedTitle.isEmpty ? currentCourse.name : combinedTitle,
                text: combinedContent,
                chapters: chapters,
                allowManagedFallback: true
            ) { [weak self] appliedRemotePlan in
                guard let self else { return }
                self.isThinking = false
                if !appliedRemotePlan {
                    self.buildStepsFromMaterials()
                    self.lessonPlanBadge = "本地模板备课"
                    self.lessonPlanDegraded = true
                }
                self.finishRepreparePresentation(hadAuthoredSteps: hadAuthoredSteps, usedPlannerAPI: appliedRemotePlan)
            }
            return
        }

        buildStepsFromMaterials()
        lessonPlanBadge = "本地模板备课"
        lessonPlanDegraded = true
        finishRepreparePresentation(hadAuthoredSteps: hadAuthoredSteps, usedPlannerAPI: false)
    }

    private func finishRepreparePresentation(hadAuthoredSteps: Bool, usedPlannerAPI: Bool) {
        startFromBeginning = true
        started = false
        stepIndex = 0
        boardSnapshots.removeAll()
        let sourceDesc = usedPlannerAPI
            ? (lessonPlanDegraded ? "规则降级版 `/v1/lesson/plan`" : "LLM `/v1/lesson/plan`")
            : "本地资料模板"
        publishBoard(
            lines: [
                "🧠 AI 备课完成 · \(currentCourse.name)",
                "共 \(currentSteps.count) 步（\(sourceDesc)）· 由《\(courseMaterials.map { $0.name }.joined(separator: "、"))》编排",
                hadAuthoredSteps ? "提示：本课原有手写教学脚本已被新备课结果替换。" : "提示：本课此前没有手写脚本，直接采用新备课结果。",
                "点 ▶ 开讲，或继续在资料台调整章节起点。"
            ],
            revealIndex: nil,
            scheduleReveal: false
        )
        caption = "已按资料重新备课，共 \(currentSteps.count) 步。开始后老师会边讲边写板书。"
        stateText = "AI 备课完成 · 等待你说开始"
        toast("AI 备课完成 · \(currentSteps.count) 步")
    }

    func nextStep() {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        if let resumeIdx = pendingResumeAfterR1Index, stepIndex + 1 >= pendingDueReviewPrefixCount {
            pendingResumeAfterR1Index = nil
            pendingDueReviewPrefixCount = 0
            stepIndex = min(max(0, resumeIdx), max(0, currentSteps.count - 1))
        } else {
            stepIndex += 1
        }
        if stepIndex >= currentSteps.count {
            finishLesson()
            return
        }
        if voiceSettings.lessonProviderMode == .remoteAgent && started {
            showTransition()
        } else {
            showStep()
        }
    }

    /// Contract v2 · bridging line before the next step ("你这一步抓住了 X，接下来我们看 Y").
    /// Remote mode asks the agent for a real transition; scripted mode simply opens the next step.
    private func showTransition() {
        let step = current
        showingPrerequisiteCard = false
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        clearGraduatedClues()
        isThinking = true
        stateText = "老师正在组织语言…"

        let context = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: step,
            visualLines: currentBoard,
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(10)),
            attemptCount: 1,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "transition",
            boardLines: currentBoard,
            recentPartialHits: recentPartialHits,
            recentMissingConcepts: recentMissingConcepts,
            hitHintRungs: hitHintRungs,
            errorGene: currentCourseErrorGene
        )
        caption = step.caption
        let tts = TTSDirectives.from(voiceSettings)
        let requestGen = answerRequestGeneration
        let targetCourseID = currentCourse.id
        let coordinator = StreamingTurnCoordinator()
        // Contract v3 · wait for the first spoken delta before publishing line 1 so the chalkboard
        // never reveals ahead of the voice, and never waits for full completion either.
        let provisionalBoard = step.board.isEmpty ? currentBoard : step.board

        runtime.decideTransition(
            context: context,
            settings: voiceSettings,
            tts: tts,
            onSpeechClause: { [weak self] clause, partialSpeech in
                Task { @MainActor [weak self] in
                    guard let self,
                          self.answerRequestGeneration == requestGen,
                          self.currentCourse.id == targetCourseID else { return }
                    if !coordinator.didStreamSpeech {
                        coordinator.didStreamSpeech = true
                        self.isThinking = false
                        if !provisionalBoard.isEmpty {
                            self.publishBoard(
                                lines: provisionalBoard,
                                revealIndex: 1,
                                snapshotTitle: "过渡 · \(step.phase)",
                                scheduleReveal: false
                            )
                        }
                        self.beginStreamingSpeech(directives: tts) { [weak self] in
                            guard let self else { return }
                            coordinator.playbackFinished = true
                            if let finalTurn = coordinator.finalTurn {
                                self.completePostSpeechAction(for: finalTurn)
                            }
                        }
                    } else {
                        self.advanceBoardRevealAlongPlan()
                    }
                    coordinator.lastPartialSpeech = partialSpeech
                    self.spokenText = partialSpeech
                    self.caption = partialSpeech
                    self.appendStreamingClause(clause, directives: tts)
                }
            },
            completion: { [weak self] turn, fallbackReason in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isThinking = false
                    guard self.answerRequestGeneration == requestGen,
                          self.currentCourse.id == targetCourseID else { return }
                    if fallbackReason.isEmpty {
                        self.isRemoteAgentReachable = true
                        self.remoteAgentStatusText = "已连通 (\(turn.providerName))"
                    } else {
                        let friendly = RemoteAgentDiagnostics.friendlyReason(fallbackReason, settings: self.voiceSettings)
                        self.isRemoteAgentReachable = false
                        self.remoteAgentStatusText = friendly
                    }
                    let replaced = coordinator.didStreamSpeech && (
                        turn.replaced
                        || turn.providerName == "scripted-fallback"
                        || turn.evidence.contains("guardian:replaced")
                    )
                    if replaced {
                        coordinator.finalTurn = nil
                        self.stopSpeaking()
                        self.deliverTransitionTurn(turn, fallbackReason: fallbackReason)
                    } else if coordinator.didStreamSpeech {
                        coordinator.finalTurn = turn
                        self.spokenText = turn.speech
                        self.caption = turn.speech
                        self.applyOpeningBoard(turn, preserveReveal: true)
                        self.recordDialogue(role: "tutor", content: turn.speech)
                        self.breezeVoice.finishStreamingSpeech()
                        if coordinator.playbackFinished {
                            self.completePostSpeechAction(for: turn)
                        }
                    } else {
                        self.deliverTransitionTurn(turn, fallbackReason: fallbackReason)
                    }
                }
            }
        )
    }

    private func deliverTransitionTurn(_ turn: LessonTurn, fallbackReason: String) {
        var validated = turn
        if validated.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validated.speech = current.speech
        }
        spokenText = validated.speech
        caption = validated.speech
        applyOpeningBoard(validated)
        recordDialogue(role: "tutor", content: validated.speech)
        speak(validated.speech, directives: validated.tts) { [weak self] in
            self?.completePostSpeechAction(for: validated)
        }
    }

    func prevStep() {
        guard started, !currentSteps.isEmpty else { return }
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        stepIndex = max(0, stepIndex - 1)
        showStep()
    }

    func jumpToStep(_ index: Int) {
        guard !currentSteps.isEmpty else { return }
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        started = true
        stepIndex = min(max(0, index), currentSteps.count - 1)
        showStep()
    }

    func exitCustomQuiz() {
        cancelPendingInteractions()
        clearCustomQuizState()
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        lastTurnFeedback = nil
        if started {
            showStep()
        } else {
            status = .idle
            stateText = "已退出专项问答"
        }
    }

    func performQuickClassroomAction(_ action: QuickClassroomAction) {
        switch action {
        case .repeatQuestion:
            repeatQuestion()
        case .slower:
            adjustSpeechRate(delta: -0.10)
            if started || awaiting {
                repeatQuestion()
            }
        case .confused, .example, .hint, .skip:
            guard let utterance = action.utterance else { return }
            if !started {
                guard isCourseReady else {
                    showingCourseSetup = true
                    toast("请先选择或导入学习资料，再开始一对一上课")
                    return
                }
                startLesson()
            }
            answerText = utterance
            submitAnswer()
        }
    }

    func quizNextWeakNode() {
        var leaves: [KnowledgeNode] = []
        var branches: [KnowledgeNode] = []
        func collect(_ node: KnowledgeNode) {
            if node.mastery != .mastered {
                if node.children.isEmpty {
                    leaves.append(node)
                } else {
                    branches.append(node)
                }
            }
            node.children.forEach(collect)
        }
        collect(currentCourse.knowledgeRoot)
        let ordered = (leaves + branches).sorted { lhs, rhs in
            let rank: (MasteryState) -> Int = { $0 == .needsReview ? 0 : 1 }
            return rank(lhs.mastery) < rank(rhs.mastery)
        }
        guard let target = ordered.first else {
            toast("当前课程所有知识节点均已掌握，可以直接开始费曼复述！")
            return
        }
        selectedNodeID = target.id
        quizKnowledgeNode(target)
    }

    func toggleSpeechRecording() {
        if !started && !awaiting && customQuestionPrompt.isEmpty {
            guard isCourseReady else {
                showingCourseSetup = true
                toast("请先选择或导入学习资料，再开始一对一上课")
                return
            }
            startLesson()
            return
        }
        if voiceReplyMode == .autoHandsFree {
            toggleHandsFreeListening()
        } else {
            togglePushToTalkRecording()
        }
    }

    func finishLesson() {
        cancelPendingInteractions()
        clearCustomQuizState()
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = false
        awaiting = false
        status = .idle

        let stats = knowledgeStats()
        let dueWrongCount = currentCourse.wrongQuestions.filter { !$0.resolved }.count
        var weakNodes: [KnowledgeNode] = []
        func collectWeak(_ node: KnowledgeNode) {
            if node.mastery != .mastered && node.children.isEmpty {
                weakNodes.append(node)
            }
            node.children.forEach(collectWeak)
        }
        collectWeak(currentCourse.knowledgeRoot)
        let weakTitles = weakNodes.prefix(3).map(\.title)
        let weakText = weakTitles.isEmpty ? "全部核心节点均已点亮" : weakTitles.joined(separator: "、")
        let nextPlan = dueWrongCount > 0
            ? "优先回访 \(dueWrongCount) 道未清错题，再把「\(weakTitles.first ?? "薄弱节点")」做一次费曼复述"
            : (weakTitles.isEmpty ? "可直接导出学习档案，按 3 天间隔复习一次巩固记忆" : "重点攻坚：\(weakText)")

        let endStatus = "下课诊断 · 掌握 \(stats.mastered) / 待巩固 \(stats.review + stats.unlearned)"
        stateText = endStatus
        lastTurnFeedback = nil
        lastSessionSummary = SessionSummary(
            courseName: currentCourse.name,
            mastered: stats.mastered,
            review: stats.review,
            unlearned: stats.unlearned,
            weakNodes: weakNodes.prefix(4).map { (id: $0.id, title: $0.title) },
            dueWrongCount: dueWrongCount,
            nextPlan: nextPlan,
            gradedTurns: sessionGradedTurns,
            correctTurns: sessionCorrectTurns,
            litNodeCount: sessionLitNodeIDs.count
        )
        let accuracyNote = sessionGradedTurns > 0
            ? "这节课你一共作答 \(sessionGradedTurns) 次，答对 \(sessionCorrectTurns) 次。"
            : ""
        let summarySpeech = "今天这节《\(currentCourse.name)》先告一段落。\(accuracyNote)当前已掌握 \(stats.mastered) 个节点，接下来\(nextPlan)。"
        let fallbackBoard = [
            "🎓 今日一对一结课诊断 · \(currentCourse.name)",
            "知识导图掌握：已掌握 \(stats.mastered) · 待清 \(stats.review) · 未学 \(stats.unlearned)",
            "薄弱锚点：\(weakText)",
            "未清错题：\(dueWrongCount) 道",
            "下一步建议：\(nextPlan)"
        ]

        if voiceSettings.lessonProviderMode == .remoteAgent {
            isThinking = true
            stateText = "老师正在生成本课 R7 个性化复盘…"
            let tts = TTSDirectives.from(voiceSettings)
            let requestGen = answerRequestGeneration
            let targetCourseID = currentCourse.id
            let coordinator = StreamingTurnCoordinator()
            let context = LessonContext(
                courseID: currentCourse.id,
                courseName: currentCourse.name,
                subjectCategory: currentCourse.category.rawValue,
                stepIndex: stepIndex,
                stepCount: currentSteps.count,
                step: currentSteps.indices.contains(stepIndex) ? currentSteps[stepIndex] : nil,
                visualLines: currentBoard,
                studentAnswer: "",
                customQuiz: nil,
                dueWrongQuestionID: activeDueWrongQuestionID,
                useDynamicLLM: false,
                dialogueHistory: Array(sessionMessages.suffix(12)),
                attemptCount: 1,
                masterySummary: buildMasterySummary(),
                materialExcerpt: buildMaterialExcerpt(),
                mode: "recap",
                boardLines: currentBoard,
                recentPartialHits: recentPartialHits,
                recentMissingConcepts: recentMissingConcepts,
                hitHintRungs: hitHintRungs,
                errorGene: currentCourseErrorGene
            )

            runtime.decideTransition(
                mode: "recap",
                context: context,
                settings: voiceSettings,
                tts: tts,
                onSpeechClause: { [weak self] clause, partialSpeech in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }
                        if !coordinator.didStreamSpeech {
                            coordinator.didStreamSpeech = true
                            self.isThinking = false
                            self.publishBoard(
                                lines: fallbackBoard,
                                revealIndex: 1,
                                snapshotTitle: "结课复盘 · \(self.currentCourse.name)",
                                scheduleReveal: false
                            )
                            self.beginStreamingSpeech(directives: tts) { [weak self] in
                                guard let self else { return }
                                coordinator.playbackFinished = true
                                self.status = .idle
                                self.stateText = endStatus
                            }
                        } else {
                            self.advanceBoardRevealAlongPlan()
                        }
                        coordinator.lastPartialSpeech = partialSpeech
                        self.spokenText = partialSpeech
                        self.caption = partialSpeech
                        self.appendStreamingClause(clause, directives: tts)
                    }
                },
                completion: { [weak self] turn, fallbackReason in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isThinking = false
                        guard self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }

                        let useRemoteRecap = fallbackReason.isEmpty
                            && !turn.providerName.hasPrefix("scripted")
                            && !turn.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                        if !useRemoteRecap {
                            if coordinator.didStreamSpeech {
                                self.stopSpeaking()
                            }
                            self.deliverLocalRecap(
                                speech: summarySpeech,
                                board: fallbackBoard,
                                endStatus: endStatus
                            )
                            return
                        }

                        self.isRemoteAgentReachable = true
                        self.remoteAgentStatusText = "已连通 (\(turn.providerName))"
                        let cleanSpeech = turn.speech.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.spokenText = cleanSpeech
                        self.caption = cleanSpeech
                        if let board = turn.board, !board.lines.isEmpty {
                            self.applyOpeningBoard(turn, preserveReveal: coordinator.didStreamSpeech)
                        } else if !coordinator.didStreamSpeech {
                            self.publishBoard(lines: fallbackBoard, snapshotTitle: "结课复盘 · \(self.currentCourse.name)")
                        }
                        self.recordDialogue(role: "tutor", content: cleanSpeech)
                        self.toast("个性化 R7 结课复盘已生成 · 支持导出 Markdown 档案")
                        if coordinator.didStreamSpeech {
                            coordinator.finalTurn = turn
                            self.breezeVoice.finishStreamingSpeech()
                            if coordinator.playbackFinished {
                                self.status = .idle
                                self.stateText = endStatus
                            }
                        } else {
                            self.speak(cleanSpeech, directives: turn.tts) { [weak self] in
                                self?.status = .idle
                                self?.stateText = endStatus
                            }
                        }
                    }
                }
            )
            return
        }

        deliverLocalRecap(speech: summarySpeech, board: fallbackBoard, endStatus: endStatus)
    }

    private func deliverLocalRecap(speech: String, board: [String], endStatus: String) {
        let tts = TTSDirectives.from(voiceSettings)
        let anchorStep = currentSteps.indices.contains(stepIndex) ? currentSteps[stepIndex] : currentSteps.last
        let recapContext = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: anchorStep ?? current,
            visualLines: currentBoard,
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(12)),
            attemptCount: 1,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "recap",
            boardLines: board,
            errorGene: currentCourseErrorGene
        )
        let scriptedRecap = ScriptedLessonPolicy.explainTurn(context: recapContext, tts: tts)
        let hookSuffix = scriptedRecap.speech.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullSpeech = hookSuffix.isEmpty ? speech : "\(speech) \(hookSuffix)"
        var combinedBoard = board
        if let recapLines = scriptedRecap.board?.lines {
            for line in recapLines where !combinedBoard.contains(line) {
                combinedBoard.append(line)
            }
        }
        caption = fullSpeech
        if !scriptedRecap.revealPlan.isEmpty {
            registerRevealPlan(
                Array(1...max(1, combinedBoard.count)),
                totalLines: combinedBoard.count
            )
        }
        publishBoard(
            lines: combinedBoard,
            revealIndex: 1,
            highlight: scriptedRecap.board?.highlightLineIndexes ?? [],
            emphasis: scriptedRecap.board?.emphasisTerms ?? [],
            snapshotTitle: "结课复盘 · \(currentCourse.name)",
            scheduleReveal: true
        )
        recordDialogue(role: "tutor", content: fullSpeech)
        toast("下课诊断已生成 · 支持导出 Markdown 档案")
        speak(fullSpeech, directives: scriptedRecap.tts) { [weak self] in
            self?.status = .idle
            self?.stateText = endStatus
        }
    }

    func repeatQuestion() {
        guard started || awaiting else { return }
        guard !spokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            toast("老师还没有提出问题")
            return
        }
        stopSpeaking()
        speechInput.stopListening()
        speak(spokenText) { [weak self] in
            self?.enterListeningState()
        }
    }

    func replayDialogue(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let wasAwaiting = awaiting && started
        stopSpeaking()
        speechInput.stopListening()
        speak(clean) { [weak self] in
            guard let self else { return }
            if wasAwaiting {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = "重听完成"
            }
        }
    }

    // Action 1: 没听懂，换个生活类比
    func explainWithAnalogy() {
        cancelPendingInteractions()
        started = true
        let analogy = current.analogySpeech.isEmpty
            ? "我们换个生活中的例子来看：把抽象符号换成具体的人和动作，先看谁改了数据、谁来读取。"
            : current.analogySpeech
        var updatedBoard = current.board
        updatedBoard.append("")
        updatedBoard.append("💡 老师换个生活类比：")
        updatedBoard.append("  \(analogy)")
        currentBoard = updatedBoard
        recordDialogue(role: "tutor", content: analogy)
        speak(analogy) { [weak self] in
            guard let self else { return }
            if self.current.mode == "ask" {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = "类比讲解完毕"
            }
        }
    }

    // Action 2: 补前置概念
    func triggerPrerequisite() {
        cancelPendingInteractions()
        started = true
        showingPrerequisiteCard = true
        let preTitle = current.prerequisiteTitle.isEmpty ? "前置基础概念补漏" : current.prerequisiteTitle
        let preSpeech = current.prerequisiteSpeech.isEmpty ? "我们先花半分钟把前置概念补齐，地基稳了再回主线。" : current.prerequisiteSpeech
        var updatedBoard = current.board
        updatedBoard.append("")
        updatedBoard.append("🧩 \(preTitle)：")
        updatedBoard.append("  \(preSpeech)")
        currentBoard = updatedBoard
        recordDialogue(role: "tutor", content: preSpeech)
        speak(preSpeech) { [weak self] in
            guard let self else { return }
            if self.current.mode == "ask" {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = "前置概念已补齐 · 可继续主线"
            }
        }
    }

    // Action 3: 费曼复述
    func startFeynmanRetell() {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        let prompt = "好，现在换你当老师！把刚才这一个点的核心因果链用你自己的话讲给我听，我在听。"
        spokenText = prompt
        caption = "费曼复述模式：把话筒交给你，用自己的大白话讲透刚才的要点。"
        customQuestionPrompt = prompt
        if !current.expectedKeywords.isEmpty {
            customExpectedKeywords = current.expectedKeywords
        } else if !currentCourse.knowledgeRoot.expectedKeywords.isEmpty {
            customExpectedKeywords = currentCourse.knowledgeRoot.expectedKeywords
        } else {
            customExpectedKeywords = MaterialPlanner.extractKeywords(from: "\(current.phase) \(current.caption)")
        }
        customRightResponse = "复述得非常清楚！你能用自己的话把因果链串起来，说明真的吃透了，不是死记硬背。"
        customWrongResponse = "整体方向对，如果再把前提条件和最终结果连起来说一遍就更完美了。"
        customSampleAnswers = ["核心是先理解它的触发场景，再看它解决了什么矛盾以及付出了什么代价"]
        currentBoard = ["✋ 费曼复述模式", "轮到你讲给老师听：用大白话梳理刚才的因果链", "要求：说清前提条件 -> 核心机制 -> 解决的矛盾"]
        recordDialogue(role: "tutor", content: prompt)
        speak(prompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    // Action 4: R5 预测后运行验真沙盒（原地展示推演结论与分支轨迹，不抹掉主黑板）
    func runVerificationSandbox(prediction: String, customTopic: String? = nil) {
        let trimmedPred = prediction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPred.isEmpty else {
            toast("先写下一句或点选你的因果预测，再开始推演验证")
            return
        }
        cancelPendingInteractions()
        started = true
        let activeTopic = customTopic ?? current.phase
        let activeKeywords = customExpectedKeywords.isEmpty ? current.expectedKeywords : customExpectedKeywords
        let result = VerificationSandboxEngine.run(
            category: currentCourse.category,
            courseName: currentCourse.name,
            topic: activeTopic,
            expectedKeywords: activeKeywords,
            prediction: trimmedPred
        )
        lastSandboxPrediction = trimmedPred
        lastSandboxResult = result
        captureBoardSnapshot(title: "R5 验真 · \(activeTopic)", lines: result.traceLines)
        recordDialogue(role: "student", content: "预测验真：\(trimmedPred)")
        recordDialogue(role: "tutor", content: result.speechSummary)
        if let freqs = result.chordFrequencies {
            musicSynth.playChord(frequencies: freqs, duration: 1.3)
        }
        speak(result.speechSummary) { [weak self] in
            guard let self else { return }
            self.status = .idle
            self.stateText = "R5 验真核对完成"
        }
    }

    /// Launches a live interactive Socratic voice checkpoint directly from any subject lab.
    func startLabSocraticQuiz(
        prompt: String,
        expectedKeywords: [String],
        rightResponse: String,
        wrongResponse: String,
        sampleAnswers: [String],
        board: [String]
    ) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        customQuestionPrompt = prompt
        customExpectedKeywords = expectedKeywords
        customRightResponse = rightResponse
        customWrongResponse = wrongResponse
        customSampleAnswers = sampleAnswers
        currentBoard = board
        recordDialogue(role: "tutor", content: prompt)
        speak(prompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func toggleHandsFreeListening() {
        if status == .speaking || voiceBusy {
            bargeInAndListen()
            return
        }
        if speechInput.isRecording {
            speechInput.stopListening()
            silenceCountdownProgress = 0
            isHoldingThought = false
            let trimmed = mergeTranscript(bufferedThoughtTranscript, with: answerText)
            bufferedThoughtTranscript = ""
            if !trimmed.isEmpty {
                answerText = trimmed
                submitAnswer()
            } else {
                status = .idle
                awaiting = false
                stateText = "已暂停收音 · 点击麦克风可继续说"
            }
        } else {
            started = true
            enterListeningState()
        }
    }

    private func syncSpeechContextualStrings() {
        var terms: [String] = [currentCourse.name, current.phase] + activeExpectedKeywords
        func collectNodes(_ node: KnowledgeNode) {
            terms.append(node.title.replacingOccurrences(of: "📄 ", with: ""))
            for child in node.children {
                collectNodes(child)
            }
        }
        collectNodes(currentCourse.knowledgeRoot)
        for card in currentCourse.vocabItems.prefix(20) {
            terms.append(card.word)
        }
        speechInput.updateContextualStrings(terms)
    }

    private func enterListeningState() {
        status = .listening
        awaiting = true
        silenceCountdownProgress = 0
        syncSpeechContextualStrings()
        if voiceReplyMode == .autoHandsFree {
            stateText = isHoldingThought
                ? "思考缓冲中 · 放心整理思路，说完点发送或恢复提交"
                : "我在听你说（自适应思考停顿，不会轻易打断）"
            // Short acoustic tail buffer prevents Mac speaker echo from tripping immediate ASR
            scheduleDelayedSpeech(0.12) { [weak self] in
                guard let self, self.status == .listening, self.awaiting else { return }
                let hold = self.isHoldingThought
                self.speechInput.startListening(localeIdentifier: self.currentCourse.speechLocale, autoSubmitOnSilence: true)
                if hold {
                    self.speechInput.setThoughtHold(true)
                }
            }
        } else {
            stateText = "等待你发言（点击麦克风或按住 Space 说话）"
            speechInput.stopListening()
        }
    }

    func togglePushToTalkRecording() {
        if status == .speaking || voiceBusy {
            bargeInAndListen()
            return
        }
        if speechInput.isRecording {
            speechInput.stopListening()
            silenceCountdownProgress = 0
            isHoldingThought = false
            let merged = mergeTranscript(bufferedThoughtTranscript, with: answerText)
            bufferedThoughtTranscript = ""
            if !merged.isEmpty {
                answerText = merged
                submitAnswer()
            } else {
                stateText = "未检测到语音，可点击麦克风或按住 Space 重试"
            }
        } else {
            started = true
            awaiting = true
            status = .listening
            stateText = "正在收音…（说完再次点击或松开 Space 提交）"
            syncSpeechContextualStrings()
            speechInput.startListening(localeIdentifier: currentCourse.speechLocale, autoSubmitOnSilence: false)
        }
    }

    func toggleThoughtHold() {
        setThoughtHold(!isHoldingThought)
    }

    func setThoughtHold(_ holding: Bool) {
        isHoldingThought = holding
        speechInput.setThoughtHold(holding)
        if holding {
            silenceCountdownProgress = 0
            let currentDraft = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !currentDraft.isEmpty {
                bufferedThoughtTranscript = currentDraft
            }
            if status == .speaking || voiceBusy {
                bargeInAndListen()
            } else if !speechInput.isRecording && awaiting {
                started = true
                enterListeningState()
            }
            stateText = "思考缓冲中 · 暂缓自动提交，想好了继续说或点发送"
            toast("已开启「再想一下」思考缓冲，不会抢提交")
        } else {
            stateText = voiceReplyMode == .autoHandsFree
                ? "已恢复自动监听 · 说完后会自动提交"
                : "等待你发言（点击麦克风说话）"
            if awaiting && !speechInput.isRecording && voiceReplyMode == .autoHandsFree {
                enterListeningState()
            }
        }
    }

    func handleSpaceKeyDown() {
        if status == .speaking || voiceBusy {
            spaceStartedRecording = false
            spacePressedAt = nil
            bargeInAndListen()
            return
        }
        guard !isThinking else { return }
        if !speechInput.isRecording {
            spaceStartedRecording = true
            spacePressedAt = Date()
            if !started {
                guard isCourseReady else {
                    showingCourseSetup = true
                    toast("请先选择或导入学习资料，再开始一对一上课")
                    return
                }
                startLesson()
                return
            }
            if voiceReplyMode == .autoHandsFree {
                started = true
                enterListeningState()
            } else {
                togglePushToTalkRecording()
            }
        } else {
            spaceStartedRecording = false
            spacePressedAt = Date()
            if voiceReplyMode == .pushToTalk {
                togglePushToTalkRecording()
            } else {
                toggleThoughtHold()
            }
        }
    }

    func handleSpaceKeyUp() {
        guard spaceStartedRecording, let pressedAt = spacePressedAt else {
            spaceStartedRecording = false
            spacePressedAt = nil
            return
        }
        let held = Date().timeIntervalSince(pressedAt)
        spaceStartedRecording = false
        spacePressedAt = nil
        if held >= 0.42 && speechInput.isRecording {
            if voiceReplyMode == .pushToTalk {
                togglePushToTalkRecording()
            } else {
                toggleHandsFreeListening()
            }
        }
    }

    func handleEscapeShortcut() {
        if status == .speaking || voiceBusy {
            cancelPendingInteractions()
            status = .idle
            stateText = "课堂已暂停 · 按 Space 或点麦克风继续"
            toast("已暂停老师讲解")
        } else if speechInput.isRecording && voiceReplyMode == .autoHandsFree && !isHoldingThought {
            setThoughtHold(true)
        }
    }

    func requestGraduatedHint() {
        let keywords = activeExpectedKeywords
        let nextLevel = min(3, revealedClueCount + 1)
        revealedClueCount = nextLevel
        hitHintRungs = max(hitHintRungs, nextLevel)

        switch nextLevel {
        case 1:
            let anchor = keywords.first.map { "「\($0)」" }
                ?? (current.prerequisiteTitle.isEmpty ? "前提条件与触发场景" : "「\(current.prerequisiteTitle)」")
            activeClueText = "线索 1/3（方向）：先别急着背结论，试着想想 \(anchor) 在这里起了什么作用？"
        case 2:
            let keyPair = keywords.prefix(2).joined(separator: " → ")
            if !keyPair.isEmpty {
                activeClueText = "线索 2/3（结构）：试着把「\(keyPair)」的因果关系用自己的话串成一句话。"
            } else if !current.prerequisiteSpeech.isEmpty {
                activeClueText = "线索 2/3（前置）：\(String(current.prerequisiteSpeech.prefix(68)))"
            } else {
                activeClueText = "线索 2/3（结构）：先说清前提条件成立时，会引发什么结果或边界变化。"
            }
        default:
            let analogy = current.analogySpeech.isEmpty
                ? "想象一个具体场景：如果把前提条件去掉，哪一步会立刻失效？用你自己的话讲出来就好。"
                : current.analogySpeech
            activeClueText = "线索 3/3（类比拆解）：\(analogy)"
        }
    }

    private func mergeTranscript(_ buffered: String, with latest: String) -> String {
        let a = buffered.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        if b.hasPrefix(a) { return b }
        if a.hasSuffix(b) { return a }
        return "\(a) \(b)"
    }

    func bargeInAndListen() {
        cancelPendingInteractions()
        started = true
        awaiting = true
        status = .listening
        let event = LessonRuntimeEvent(
            id: UUID().uuidString,
            timestamp: TutorEventLog.isoString(),
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            kind: "barge_in",
            policy: voiceSettings.lessonProviderMode.rawValue,
            accepted: nil,
            confidence: 1.0,
            nextAction: LessonNextAction.listen.rawValue,
            speech: "",
            boardLines: currentBoard,
            expectedConcepts: [],
            evidence: ["user:barge-in"],
            masteryDeltas: [],
            latencyMs: 0,
            fallbackReason: "",
            visualLines: currentBoard,
            studentAnswer: "",
            tts: TTSDirectives.from(voiceSettings),
            estimatedTokens: 0
        )
        TutorEventLog.append(event)
        toast("已打断老师讲解，请直接开口")
        enterListeningState()
    }

    func bargeInByVoice(utterance: String) {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        bargeInAndListen()
        let pureStopKeywords: Set<String> = ["等等", "停一下", "停", "打住", "暂停", "先别讲", "等一下"]
        if pureStopKeywords.contains(trimmed) {
            speechInput.clearBargeInPrefix()
        } else if !trimmed.isEmpty {
            speechInput.armBargeInPrefix(trimmed)
            answerText = trimmed
            stateText = "已听到打断：「\(trimmed.prefix(18))」请继续补充…"
        }
    }

    func simulateVoiceReply(_ text: String) {
        answerText = text
        if !started { started = true }
        if !awaiting { awaiting = true }
        submitAnswer()
    }

    func answerWrongQuestion(_ item: WrongQuestionItem, answer: String) {
        cancelPendingInteractions()
        clearCustomQuizState()
        started = true
        awaiting = true
        activeDueWrongQuestionID = item.id
        activeNodeQuizID = item.linkedNodeID
        customQuestionPrompt = item.question
        customExpectedKeywords = item.expectedReviewKeywords
        let nextHitCount = item.streakCount + 1
        customRightResponse = nextHitCount >= 3
            ? "太棒了！\(item.code) 已连续答对 3/3 次，正式从错题队列毕业！"
            : "漂亮！\(item.code) 这遍因果链讲透了（连对 \(nextHitCount)/3 次），已按 1→3→7 天规则延后下次抽查。"
        let hintKeys = item.expectedReviewKeywords.prefix(2).joined(separator: "、")
        customWrongResponse = "方向接近了，先别看标准答案——试着围绕「\(hintKeys.isEmpty ? "前提条件与核心因果" : hintKeys)」再顺一遍看看。"
        customSampleAnswers = item.options.first.map { [$0.answerValue] } ?? [item.gradingCriteria]
        answerText = answer
        submitAnswer()
    }

    func quizWrongQuestion(_ item: WrongQuestionItem) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        activeDueWrongQuestionID = item.id
        activeNodeQuizID = item.linkedNodeID
        customQuestionPrompt = item.question
        customExpectedKeywords = item.expectedReviewKeywords
        let nextHitCount = item.streakCount + 1
        customRightResponse = nextHitCount >= 3
            ? "太棒了！\(item.code) 已连续答对 3/3 次，正式从错题队列毕业！"
            : "漂亮！\(item.code) 这遍因果链讲透了（连对 \(nextHitCount)/3 次），已按 1→3→7 天规则延后下次抽查。"
        let hintKeys = item.expectedReviewKeywords.prefix(2).joined(separator: "、")
        customWrongResponse = "再想一想，先把「\(hintKeys.isEmpty ? "前置条件与结论" : hintKeys)」串成因果句，直接开口说给我听。"
        customSampleAnswers = item.options.first.map { [$0.answerValue] } ?? [item.gradingCriteria]
        currentBoard = [
            "📝 R1 错题语音回访 · \(item.code)",
            "问题：\(item.question)",
            "进度：连对 \(item.streakCount)/3 次（1→3→7 天）",
            "原则：只记问题不露答案，请直接语音作答"
        ]
        let promptSpeech = "来回炉一道错题：\(item.question)"
        recordDialogue(role: "tutor", content: promptSpeech)
        speak(promptSpeech) { [weak self] in
            self?.enterListeningState()
        }
    }

    func dismissWrongQuestion(_ item: WrongQuestionItem, reason: String = "口述确认无需再考（已废除）") {
        guard let idx = currentCourse.wrongQuestions.firstIndex(where: { $0.id == item.id }) else { return }
        var updated = currentCourse
        updated.wrongQuestions[idx].dismissed = true
        updated.wrongQuestions[idx].scheduleBadge = "🗑 已废除 · \(reason)"
        if activeDueWrongQuestionID == item.id {
            activeDueWrongQuestionID = nil
            clearCustomQuizState()
        }
        currentCourse = updated
        refreshObsidianGraph()
        toast("已废除考点 \(item.code)，不再占用 R1 复习名额")
    }

    func restoreWrongQuestion(_ item: WrongQuestionItem) {
        guard let idx = currentCourse.wrongQuestions.firstIndex(where: { $0.id == item.id }) else { return }
        var updated = currentCourse
        updated.wrongQuestions[idx].dismissed = false
        updated.wrongQuestions[idx].resolved = false
        updated.wrongQuestions[idx].streakCount = 0
        updated.wrongQuestions[idx].intervalDays = 1
        updated.wrongQuestions[idx].dueAt = Date()
        updated.wrongQuestions[idx].scheduleBadge = "今天待清 · 连对 0/3"
        currentCourse = updated
        refreshObsidianGraph()
        toast("已将 \(item.code) 恢复到待回访队列")
    }

    func enqueueOrResetWrongQuestion(from step: LessonStep?, quizNode: KnowledgeNode?, reason: String) {
        let questionText: String
        let criteria: String
        let keywords: [String]
        let linkedID: String?
        if let node = quizNode {
            questionText = node.quizPrompt
            criteria = node.summary.isEmpty ? node.expectedKeywords.joined(separator: "、") : node.summary
            keywords = node.expectedKeywords
            linkedID = node.id
        } else if let step {
            let tail = step.speech.components(separatedBy: CharacterSet(charactersIn: "。")).last(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? step.speech
            questionText = tail.trimmingCharacters(in: .whitespacesAndNewlines)
            criteria = step.sampleVoiceAnswers.first ?? step.expectedKeywords.joined(separator: "、")
            keywords = step.expectedKeywords
            linkedID = step.linkedNodeID ?? resolveMatchingNodeID(for: step)
        } else {
            return
        }
        guard !questionText.isEmpty else { return }

        var updated = currentCourse
        if let existingIdx = updated.wrongQuestions.firstIndex(where: {
            (!$0.dismissed && linkedID != nil && $0.linkedNodeID == linkedID) ||
            $0.question == questionText
        }) {
            updated.wrongQuestions[existingIdx].dismissed = false
            updated.wrongQuestions[existingIdx].resolved = false
            updated.wrongQuestions[existingIdx].streakCount = 0
            updated.wrongQuestions[existingIdx].intervalDays = 1
            updated.wrongQuestions[existingIdx].dueAt = Date()
            updated.wrongQuestions[existingIdx].scheduleBadge = "今天待清 · \(reason)"
            currentCourse = updated
            refreshObsidianGraph()
            return
        }

        let code = "Q-\(updated.wrongQuestions.count + 1)"
        let formattedCriteria = keywords.isEmpty
            ? criteria
            : "判分因果链：\(keywords.joined(separator: "、"))（\(criteria)）"
        let newItem = WrongQuestionItem(
            id: "wq-auto-\(UUID().uuidString.prefix(8))",
            code: code,
            scheduleBadge: "今天待清 · \(reason)",
            resolved: false,
            question: questionText,
            gradingCriteria: formattedCriteria,
            options: [],
            dueAt: Date(),
            lastReviewedAt: nil,
            intervalDays: 1,
            easeFactor: 2.5,
            attemptCount: 0,
            streakCount: 0,
            dismissed: false,
            linkedNodeID: linkedID
        )
        updated.wrongQuestions.insert(newItem, at: 0)
        currentCourse = updated
        refreshObsidianGraph()
    }

    /// Intercepts natural hands-free spoken classroom control commands before rubric grading.
    @discardableResult
    func tryHandleVoiceClassroomCommand(_ rawAnswer: String) -> Bool {
        let lower = rawAnswer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty, lower.count <= 24 else { return false }

        if ["暂停", "停一下", "先停一下", "暂停上课", "休息一下"].contains(where: { lower == $0 || lower.contains($0) }) {
            cancelPendingInteractions()
            awaiting = false
            status = .idle
            stateText = "课堂已暂停 · 点麦克风可继续"
            toast("已按你的语音指令暂停课堂")
            return true
        }
        if ["记入笔记", "同步笔记", "沉淀笔记", "保存笔记", "生成笔记"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            syncToObsidianVault()
            return true
        }
        if ["打开笔记", "双链笔记", "写笔记", "笔记台"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            openBuiltInNoteWorkbench(preferCategory: .dailyReview)
            speak("已为你打开内置 Markdown 笔记库，可以直接阅读或编辑双向链接、任务清单和课堂复盘。") { [weak self] in
                self?.status = .idle
            }
            return true
        }
        if ["打开星图", "看图谱", "节点图谱", "看星图", "知识图谱", "关系图谱"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            if !enabledModules.contains(.knowledgeMap) { toggleModule(.knowledgeMap) }
            activeModule = .knowledgeMap
            refreshObsidianGraph()
            speak("已为你切换到双链关系图谱，可以拖拽节点、切换局部或全库图谱，双击就能直达对应 Markdown 笔记。") { [weak self] in
                self?.status = .idle
            }
            return true
        }
        if ["这题不考了", "废除这题", "移出队列", "不用考了"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            let target = activeDueWrongQuestionID.flatMap { id in
                currentCourse.wrongQuestions.first(where: { $0.id == id && !$0.dismissed })
            } ?? runtime.curriculum.prioritizeDue(currentCourse.wrongQuestions, now: Date()).first(where: { !$0.dismissed })
            if let item = target {
                dismissWrongQuestion(item)
                let isInR1Step = started && current.phase.hasPrefix("R1 ·")
                speak("明白，已经把「\(item.code)」标记为已废除考点，不再占用你的复习名额。") { [weak self] in
                    guard let self else { return }
                    if isInR1Step {
                        self.nextStep()
                    } else {
                        self.status = .idle
                    }
                }
            } else {
                toast("当前没有可废除的到期错题")
            }
            return true
        }
        if ["抽查我", "考考我", "抽查错题"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            if let due = runtime.curriculum.prioritizeDue(currentCourse.wrongQuestions, now: Date()).first(where: { !$0.dismissed && $0.isDueForReview(at: Date()) }) {
                quizWrongQuestion(due)
            } else {
                quizNextWeakNode()
            }
            return true
        }
        if ["补前置", "先补基础", "补一下前置", "补10分钟前置"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            triggerPrerequisite()
            return true
        }
        if ["费曼复述", "开始费曼", "换我来讲", "我来当老师"].contains(where: { lower.contains($0) }) {
            recordDialogue(role: "student", content: rawAnswer)
            startFeynmanRetell()
            return true
        }
        if ["重读一遍", "再念一遍问题"].contains(where: { lower.contains($0) }) {
            repeatQuestion()
            return true
        }
        return false
    }

    @MainActor
    private final class StreamingTurnCoordinator {
        var didStreamSpeech = false
        var playbackFinished = false
        var finalTurn: LessonTurn?
        var lastPartialSpeech = ""
    }

    func submitAnswer() {
        let mergedInput = mergeTranscript(bufferedThoughtTranscript, with: answerText)
        let answer = mergedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else {
            toast("请直接开口说话、点模拟语音气泡，或输入几个字回答老师")
            return
        }
        speechInput.stopListening()
        silenceCountdownProgress = 0
        isHoldingThought = false
        bufferedThoughtTranscript = ""
        awaiting = false
        answerText = ""
        if tryHandleVoiceClassroomCommand(answer) {
            return
        }
        clearGraduatedClues()
        answerRequestGeneration += 1
        let requestGen = answerRequestGeneration
        let targetCourseID = currentCourse.id

        let hasCustomQuiz = !customQuestionPrompt.isEmpty || !customExpectedKeywords.isEmpty || !customRightResponse.isEmpty
        let customQuiz: CustomQuizContext? = hasCustomQuiz
            ? CustomQuizContext(
                question: customQuestionPrompt,
                expectedKeywords: customExpectedKeywords,
                rightResponse: customRightResponse,
                wrongResponse: customWrongResponse,
                nodeID: activeNodeQuizID,
                sampleAnswers: customSampleAnswers
            )
            : nil

        let qKey = customQuiz != nil
            ? "\(currentCourse.id)::quiz::\(String(customQuestionPrompt.prefix(48)))"
            : "\(currentCourse.id)::step::\(stepIndex)"
        if qKey == activeQuestionKey {
            currentQuestionAttemptCount += 1
        } else {
            activeQuestionKey = qKey
            currentQuestionAttemptCount = 1
        }
        recordDialogue(role: "student", content: answer)

        let context = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: customQuiz == nil ? current : nil,
            visualLines: currentBoard,
            studentAnswer: answer,
            customQuiz: customQuiz,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(10)),
            attemptCount: currentQuestionAttemptCount,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "ask",
            boardLines: currentBoard,
            recentPartialHits: recentPartialHits,
            recentMissingConcepts: recentMissingConcepts,
            hitHintRungs: hitHintRungs,
            errorGene: currentCourseErrorGene
        )
        let tts = TTSDirectives.from(voiceSettings)

        if voiceSettings.lessonProviderMode == .remoteAgent {
            // Do not pre-write local scripted feedback before the remote Agent responds,
            // avoiding a jarring "wrong -> correct" banner flash.
            lastTurnFeedback = nil
            isThinking = true
            stateText = "老师正在认真听并推敲…"
            let coordinator = StreamingTurnCoordinator()
            let provisionalBoard: [String] = {
                if !currentBoard.isEmpty { return currentBoard }
                if let customQuiz { return [customQuiz.question] }
                return current.board
            }()

            runtime.decideAsync(
                context: context,
                settings: voiceSettings,
                tts: tts,
                onSpeechClause: { [weak self] clause, partialSpeech in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }
                        if !coordinator.didStreamSpeech {
                            coordinator.didStreamSpeech = true
                            self.isThinking = false
                            if !provisionalBoard.isEmpty && (self.currentBoard.isEmpty || self.boardRevealCount == 0) {
                                self.publishBoard(
                                    lines: provisionalBoard,
                                    revealIndex: 1,
                                    scheduleReveal: false
                                )
                            }
                            self.beginStreamingSpeech(directives: tts) { [weak self] in
                                guard let self,
                                      self.answerRequestGeneration == requestGen,
                                      self.currentCourse.id == targetCourseID else { return }
                                coordinator.playbackFinished = true
                                if let finalTurn = coordinator.finalTurn {
                                    self.completePostSpeechAction(for: finalTurn)
                                }
                            }
                        } else {
                            // "Write while talking": each subsequent spoken clause pushes the board forward,
                            // following the turn's revealPlan when one has already been registered.
                            self.advanceBoardRevealAlongPlan()
                        }
                        coordinator.lastPartialSpeech = partialSpeech
                        self.spokenText = partialSpeech
                        self.caption = partialSpeech
                        self.appendStreamingClause(clause, directives: tts)
                    }
                },
                completion: { [weak self] turn, event in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isThinking = false
                        guard self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }
                        var mutableEvent = event
                        if !mutableEvent.fallbackReason.isEmpty {
                            let friendly = RemoteAgentDiagnostics.friendlyReason(mutableEvent.fallbackReason, settings: self.voiceSettings)
                            self.isRemoteAgentReachable = false
                            self.remoteAgentStatusText = friendly
                            self.toast("\(friendly)（已回退脚本引擎）")
                        } else {
                            self.isRemoteAgentReachable = true
                            self.remoteAgentStatusText = turn.evidence.contains("gateway-no-api-key")
                                ? "本地网关已连通（未填 API Key · 规则模式）"
                                : "已连通 (\(turn.providerName))"
                        }
                        let guardianReplacedStream = coordinator.didStreamSpeech && (
                            turn.replaced
                            || turn.providerName == "scripted-fallback"
                            || turn.evidence.contains("guardian:replaced")
                            || turn.evidence.contains("guardian:answer-leaked")
                            || turn.evidence.contains("guardian:blocked-unverified-mastery")
                        )
                        if guardianReplacedStream {
                            coordinator.finalTurn = nil
                            self.stopSpeaking()
                            self.apply(turn: turn, event: &mutableEvent, dueWrongID: context.dueWrongQuestionID, skipSpeech: false)
                        } else if coordinator.didStreamSpeech {
                            coordinator.finalTurn = turn
                            self.spokenText = turn.speech
                            self.caption = turn.speech
                            self.apply(turn: turn, event: &mutableEvent, dueWrongID: context.dueWrongQuestionID, skipSpeech: true)
                            self.breezeVoice.finishStreamingSpeech()
                            if coordinator.playbackFinished {
                                self.completePostSpeechAction(for: turn)
                            }
                        } else {
                            self.apply(turn: turn, event: &mutableEvent, dueWrongID: context.dueWrongQuestionID, skipSpeech: false)
                        }
                    }
                }
            )
            return
        }

        // All offline / scripted grading routes strictly through TutorRuntime + LessonGuardian.
        let decision = runtime.decide(context: context, tts: tts)
        var event = decision.event
        apply(turn: decision.turn, event: &event, dueWrongID: context.dueWrongQuestionID)
    }

    func apply(turn: LessonTurn, event: inout LessonRuntimeEvent, dueWrongID: String? = nil, skipSpeech: Bool = false) {
        isThinking = false
        recentPartialHits = turn.partialHits
        recentMissingConcepts = turn.missingConcepts
        if turn.scaffoldLevel > 0 {
            hitHintRungs = max(hitHintRungs, min(3, turn.scaffoldLevel))
        }
        if !turn.errorType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var genes = errorGeneByCourse[currentCourse.id] ?? [:]
            genes[turn.errorType, default: 0] += 1
            errorGeneByCourse[currentCourse.id] = genes
            persistState()
            refreshObsidianGraph()
        }
        if turn.kind != .explain {
            lastTurnFeedback = TurnFeedback.from(turn: turn, attempt: max(1, currentQuestionAttemptCount))
            sessionGradedTurns += 1
            if turn.accepted == true {
                sessionCorrectTurns += 1
            }
        }
        if let board = turn.board {
            if !turn.revealPlan.isEmpty {
                registerRevealPlan(turn.revealPlan, totalLines: board.lines.count)
            }
            publishBoard(
                lines: board.lines,
                revealIndex: board.visibleLineCount,
                highlight: board.highlightLineIndexes,
                strike: board.strikeLineIndexes,
                emphasis: board.emphasisTerms,
                snapshotTitle: turn.rStage.isEmpty ? current.phase : "\(current.phase) · \(turn.rStage)",
                scheduleReveal: turn.kind == .explain
            )
        }
        if !turn.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordDialogue(role: "tutor", content: turn.speech)
        }
        var appliedNodeIDs = Set(turn.masteryDeltas.map(\.nodeID))
        for delta in turn.masteryDeltas {
            updateNodeMastery(nodeID: delta.nodeID, to: delta.state)
            if delta.state == .mastered {
                recentlyLitNodeIDs.insert(delta.nodeID)
                sessionLitNodeIDs.insert(delta.nodeID)
                toast("恭喜！该知识点节点已点亮为「已掌握」")
            } else {
                toast("知识点节点已更新为「\(delta.state.rawValue)」")
            }
        }
        if turn.kind == .grade && (turn.accepted ?? turn.clearWrongQuestion),
           let matchedNodeID = resolveMatchingNodeID(for: current),
           !appliedNodeIDs.contains(matchedNodeID),
           let node = findNode(id: matchedNodeID, in: currentCourse.knowledgeRoot),
           node.mastery != .mastered {
            appliedNodeIDs.insert(matchedNodeID)
            updateNodeMastery(nodeID: matchedNodeID, to: .mastered)
            recentlyLitNodeIDs.insert(matchedNodeID)
            sessionLitNodeIDs.insert(matchedNodeID)
            toast("已自动点亮知识点「\(node.title)」")
        }
        let preClearNodeQuizID = activeNodeQuizID ?? turn.masteryDeltas.first?.nodeID
        let preClearVocabID = activeVocabQuizID
        if (turn.accepted ?? false),
           let vocabID = preClearVocabID,
           let vocabIdx = currentCourse.vocabItems.firstIndex(where: { $0.id == vocabID }) {
            var updatedCourse = currentCourse
            if !updatedCourse.vocabItems[vocabIdx].mastered {
                updatedCourse.vocabItems[vocabIdx].mastered = true
                currentCourse = updatedCourse
                toast("词卡《\(updatedCourse.vocabItems[vocabIdx].word)》已点亮为「已掌握」")
            }
        }
        if let dueWrongID, turn.kind != .explain {
            attemptedWrongQuestionIDs.insert(dueWrongID)
        }
        if turn.clearCustomQuiz {
            clearCustomQuizState()
        }
        if turn.kind != .explain && (turn.accepted == true || turn.nextAction == .advance || turn.clearCustomQuiz) {
            currentQuestionAttemptCount = 0
            activeQuestionKey = ""
            clearGraduatedClues()
        }
        let turnConcluded = (turn.accepted == true)
            || turn.nextAction == .advance
            || turn.clearCustomQuiz
            || turn.evidence.contains("scaffold:attempt-bridge")
            || turn.evidence.contains("meta-intent:skip")
        if turn.kind != .explain && !currentCourse.wrongQuestions.isEmpty && turnConcluded {
            let accepted = turn.accepted ?? turn.clearWrongQuestion
            if let dueWrongID, let idx = currentCourse.wrongQuestions.firstIndex(where: { $0.id == dueWrongID }) {
                var updated = currentCourse
                let quality = SpacedRepetitionScheduler.quality(
                    hitHintRungs: accepted ? hitHintRungs : 3
                )
                updated.wrongQuestions[idx] = SpacedRepetitionScheduler.review(
                    updated.wrongQuestions[idx],
                    quality: quality,
                    now: Date()
                )
                activeDueWrongQuestionID = nil
                currentCourse = updated
                refreshObsidianGraph()
            }
        }
        let shouldAutoEnqueueWrongQuestion = dueWrongID == nil
            && (turn.kind == .grade || turn.kind == .nodeQuiz)
            && (turn.evidence.contains("scaffold:attempt-bridge") || turn.evidence.contains("meta-intent:skip"))
        if shouldAutoEnqueueWrongQuestion {
            let quizNode = turn.kind == .nodeQuiz
                ? findNode(id: preClearNodeQuizID ?? selectedNodeID, in: currentCourse.knowledgeRoot)
                : nil
            let reason = turn.evidence.contains("meta-intent:skip") ? "课堂跳过，已自动加入回访" : "三轮引导未通过，已自动加入 R4 队列"
            enqueueOrResetWrongQuestion(from: quizNode == nil ? current : nil, quizNode: quizNode, reason: reason)
        }

        event.speech = turn.speech
        event.nextAction = turn.nextAction.rawValue
        event.confidence = turn.confidence
        event.evidence = turn.evidence
        if persistenceEnabled {
            TutorEventLog.append(event)
        }

        guard !skipSpeech else { return }

        speak(turn.speech, directives: turn.tts) { [weak self] in
            self?.completePostSpeechAction(for: turn)
        }
    }

    private func completePostSpeechAction(for turn: LessonTurn) {
        switch turn.nextAction {
        case .hold:
            status = .idle
            stateText = turn.kind == .nodeQuiz ? "点评完成" : "这一轮讲完了"
        case .advance:
            if turn.kind == .explain {
                awaiting = false
                status = .idle
                stateText = "这一小步讲完了"
            }
            scheduleAdvance(after: turn.advanceDelay)
        case .listen:
            enterListeningState()
        }
    }

    func showStep() {
        let step = current
        showingPrerequisiteCard = false
        lastTurnFeedback = nil
        lastSandboxResult = nil
        lastSandboxPrediction = ""
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        clearGraduatedClues()
        resetTurnTelemetry()

        let context = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: step,
            visualLines: currentBoard,
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(10)),
            attemptCount: 1,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "explain",
            boardLines: currentBoard,
            recentPartialHits: [],
            recentMissingConcepts: [],
            hitHintRungs: 0,
            errorGene: currentCourseErrorGene
        )
        caption = step.caption
        let tts = TTSDirectives.from(voiceSettings)

        if voiceSettings.lessonProviderMode == .remoteAgent {
            // Contract v2/v3: the tutor must actually speak; clear any pre-lesson or prior-step
            // board lines until the very first spoken delta arrives so board reveal never leads voice.
            isThinking = true
            stateText = "老师正在组织语言…"
            spokenText = ""
            isPublishingSteppedBoard = true
            currentBoard = []
            isPublishingSteppedBoard = false
            boardRevealCount = 0
            let requestGen = answerRequestGeneration
            let targetCourseID = currentCourse.id
            let coordinator = StreamingTurnCoordinator()
            // Contract v3 · wait for the very first spoken delta before revealing line 1 so the
            // chalkboard neither leads the voice nor lags until completion.
            let provisionalBoard = step.board.isEmpty ? currentBoard : step.board

            runtime.decideOpening(
                context: context,
                settings: voiceSettings,
                tts: tts,
                onSpeechClause: { [weak self] clause, partialSpeech in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }
                        if !coordinator.didStreamSpeech {
                            coordinator.didStreamSpeech = true
                            self.isThinking = false
                            if !provisionalBoard.isEmpty {
                                self.publishBoard(
                                    lines: provisionalBoard,
                                    revealIndex: 1,
                                    snapshotTitle: "\(step.phase) · 开讲",
                                    scheduleReveal: false
                                )
                            }
                            self.beginStreamingSpeech(directives: tts) { [weak self] in
                                guard let self else { return }
                                coordinator.playbackFinished = true
                                if let finalTurn = coordinator.finalTurn {
                                    self.completePostSpeechAction(for: finalTurn)
                                }
                            }
                        } else {
                            self.advanceBoardRevealAlongPlan()
                        }
                        coordinator.lastPartialSpeech = partialSpeech
                        self.spokenText = partialSpeech
                        self.caption = partialSpeech
                        self.appendStreamingClause(clause, directives: tts)
                    }
                },
                completion: { [weak self] turn, fallbackReason in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isThinking = false
                        guard self.answerRequestGeneration == requestGen,
                              self.currentCourse.id == targetCourseID else { return }
                        if !fallbackReason.isEmpty {
                            let friendly = RemoteAgentDiagnostics.friendlyReason(fallbackReason, settings: self.voiceSettings)
                            self.isRemoteAgentReachable = false
                            self.remoteAgentStatusText = friendly
                        } else {
                            self.isRemoteAgentReachable = true
                            self.remoteAgentStatusText = "已连通 (\(turn.providerName))"
                        }
                        let replaced = coordinator.didStreamSpeech && (
                            turn.replaced
                            || turn.providerName == "scripted-fallback"
                            || turn.evidence.contains("guardian:replaced")
                        )
                        if replaced {
                            coordinator.finalTurn = nil
                            self.stopSpeaking()
                            self.deliverOpeningTurn(turn, fallbackReason: fallbackReason)
                        } else if coordinator.didStreamSpeech {
                            coordinator.finalTurn = turn
                            self.spokenText = turn.speech
                            self.caption = turn.speech
                            self.applyOpeningBoard(turn, preserveReveal: true)
                            self.recordDialogue(role: "tutor", content: turn.speech)
                            self.breezeVoice.finishStreamingSpeech()
                            if coordinator.playbackFinished {
                                self.completePostSpeechAction(for: turn)
                            }
                        } else {
                            self.deliverOpeningTurn(turn, fallbackReason: fallbackReason)
                        }
                    }
                }
            )
            return
        }

        let decision = runtime.explain(context: context, tts: tts)
        var event = decision.event
        apply(turn: decision.turn, event: &event)
    }

    /// Applies the board of a remotely generated opening turn without re-speaking it.
    /// `preserveReveal` keeps whatever the streaming clause cadence already wrote and
    /// schedules stepwise reveal if lines remain hidden after completion.
    private func applyOpeningBoard(_ turn: LessonTurn, preserveReveal: Bool = false) {
        if let board = turn.board {
            let alreadyRevealed = boardRevealCount
            if !turn.revealPlan.isEmpty {
                registerRevealPlan(turn.revealPlan, totalLines: board.lines.count)
            }
            publishBoard(
                lines: board.lines,
                revealIndex: board.visibleLineCount,
                highlight: board.highlightLineIndexes,
                strike: board.strikeLineIndexes,
                emphasis: board.emphasisTerms,
                snapshotTitle: turn.rStage.isEmpty ? current.phase : "\(current.phase) · \(turn.rStage)",
                scheduleReveal: true,
                preserveMinReveal: preserveReveal ? max(1, alreadyRevealed) : nil
            )
            if boardRevealCount >= board.lines.count {
                pendingRevealPlan = []
                revealPlanCursor = 0
            }
        }
    }

    /// Full delivery of a non-streamed opening turn (fallback or replaced content).
    private func deliverOpeningTurn(_ turn: LessonTurn, fallbackReason: String) {
        var validated = turn
        let context = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: current,
            visualLines: currentBoard,
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(10)),
            attemptCount: 1,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "explain",
            boardLines: currentBoard,
            errorGene: currentCourseErrorGene
        )
        validated = runtime.guardian.validate(validated, context: context)
        if validated.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validated.speech = current.speech
        }
        spokenText = validated.speech
        caption = validated.speech
        applyOpeningBoard(validated)
        recordDialogue(role: "tutor", content: validated.speech)
        if persistenceEnabled {
            var event = LessonRuntimeEvent(
                id: UUID().uuidString,
                timestamp: TutorEventLog.isoString(),
                courseID: currentCourse.id,
                courseName: currentCourse.name,
                stepIndex: stepIndex,
                stepCount: currentSteps.count,
                kind: LessonTurnKind.explain.rawValue,
                policy: fallbackReason.isEmpty ? validated.providerName : "remote_agent->scripted",
                accepted: nil,
                confidence: validated.confidence,
                nextAction: validated.nextAction.rawValue,
                speech: validated.speech,
                boardLines: currentBoard,
                expectedConcepts: validated.expectedConcepts,
                evidence: validated.evidence,
                masteryDeltas: [],
                latencyMs: 0,
                fallbackReason: fallbackReason,
                visualLines: currentBoard,
                studentAnswer: "",
                tts: validated.tts,
                estimatedTokens: validated.estimatedTokens
            )
            event.fallbackReason = fallbackReason
            TutorEventLog.append(event)
        }
        speak(validated.speech, directives: validated.tts) { [weak self] in
            self?.completePostSpeechAction(for: validated)
        }
    }

    func recordDialogue(role: String, content: String) {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let cid = currentCourse.id
        var list = dialogueByCourse[cid] ?? []
        if let last = list.last, last.role == role, last.content == clean {
            return
        }
        list.append(DialogueEntry(role: role, content: clean))
        if list.count > 30 {
            list = Array(list.suffix(30))
        }
        dialogueByCourse[cid] = list
        if persistenceEnabled {
            persistState()
        }
    }

    func clearSessionDialogue() {
        dialogueByCourse[currentCourse.id] = []
        toast("已清空本课对话实录")
    }

    var activeExpectedKeywords: [String] {
        !customExpectedKeywords.isEmpty ? customExpectedKeywords : current.expectedKeywords
    }

    func buildMasterySummary() -> String {
        var flat: [KnowledgeNode] = []
        func walk(_ node: KnowledgeNode) {
            flat.append(node)
            for child in node.children { walk(child) }
        }
        walk(currentCourse.knowledgeRoot)
        let total = max(1, flat.count)
        let mastered = flat.filter { $0.mastery == .mastered }.count
        let weakTitles = flat.filter { $0.mastery != .mastered }.prefix(4).map { "\($0.title)(\($0.mastery.rawValue))" }
        let dueWrong = currentCourse.wrongQuestions.filter { !$0.resolved }.count
        return "节点掌握 \(mastered)/\(total)；待突破：\(weakTitles.isEmpty ? "无" : weakTitles.joined(separator: "、"))；未清错题 \(dueWrong) 道"
    }

    func resolveMatchingNodeID(for step: LessonStep) -> String? {
        if let linked = step.linkedNodeID,
           findNode(id: linked, in: currentCourse.knowledgeRoot) != nil {
            return linked
        }
        var candidates: [KnowledgeNode] = []
        func collect(_ node: KnowledgeNode) {
            if node.children.isEmpty {
                candidates.append(node)
            } else {
                for child in node.children { collect(child) }
            }
        }
        collect(currentCourse.knowledgeRoot)
        let phaseLower = step.phase.lowercased()
        let captionLower = step.caption.lowercased()
        if let exactTitleMatch = candidates.first(where: { node in
            let t = node.title.lowercased()
            return t.count >= 2 && (phaseLower.contains(t) || captionLower.contains(t))
        }) {
            return exactTitleMatch.id
        }
        let stepKeys = step.expectedKeywords.map { $0.lowercased() }
        if !stepKeys.isEmpty {
            return candidates.first { node in
                let blob = "\(node.title) \(node.summary)".lowercased()
                return stepKeys.contains { $0.count >= 2 && blob.contains($0) }
            }?.id
        }
        return nil
    }

    func buildMaterialExcerpt() -> String {
        var base = current.sourceExcerpt
        if base.isEmpty {
            let mats = materialsByCourse[currentCourse.id] ?? []
            let stepPhase = current.phase
            for mat in mats {
                if let ch = mat.chapters.first(where: { stepPhase.contains($0.title) || $0.sections.contains(where: { stepPhase.contains($0) }) }) {
                    base = "《\(mat.name)》· \(ch.title)：\(ch.summary)"
                    break
                }
            }
            if base.isEmpty, let first = mats.first {
                base = "《\(first.name)》：\(first.content.prefix(320))"
            }
        }
        let shared = sharedWorkbenchContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shared.isEmpty else { return base }
        if base.isEmpty {
            return "[共享当前右侧工作台画面]\n\(shared)"
        }
        return "\(base)\n\n[共享当前右侧工作台画面]\n\(shared)"
    }

    private func scheduleAdvance(after delay: Double) {
        finishWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.started, !self.awaiting else { return }
                self.nextStep()
            }
        }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleDelayedSpeech(_ delay: Double, action: @escaping @MainActor () -> Void) {
        pendingSpeechDelayWork?.cancel()
        let work = DispatchWorkItem {
            Task { @MainActor in
                action()
            }
        }
        pendingSpeechDelayWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func pauseConflictingMusicForSpeech() {
        musicSynth.stopMelody()
        if musicSynth.isMetronomeRunning {
            musicSynth.stopMetronome()
            toast("已自动暂停节拍器，避免干扰讲解与收音")
        }
    }

    func playPianoPreview(frequencies: [Double], duration: Double = 0.9) {
        if status == .speaking || voiceBusy {
            stopSpeaking()
            status = .idle
            stateText = "琴键试听中 · 可随时继续对话"
        }
        musicSynth.playChord(frequencies: frequencies, duration: duration)
    }

    func playMelodyPreview(notes: [(freq: Double, duration: Double)]) {
        if status == .speaking || voiceBusy {
            stopSpeaking()
            status = .idle
            stateText = "旋律示范播放中"
        }
        musicSynth.playMelody(notes: notes)
    }

    func toggleMetronomeSafely() {
        if !musicSynth.isMetronomeRunning && (status == .speaking || voiceBusy) {
            stopSpeaking()
            status = .idle
            stateText = "节拍器练习中"
        }
        musicSynth.toggleMetronome()
    }

    func speak(_ text: String, directives: TTSDirectives? = nil, completion: @escaping () -> Void) {
        stopSpeaking()
        speechInput.stopListening()
        pauseConflictingMusicForSpeech()
        spokenText = text
        caption = text
        status = .speaking
        let trackLabel: String = {
            if voiceSettings.providerTrack == "cloud_realtime_pro" { return "云端实时 Pro" }
            if voiceSettings.providerTrack == "system_instant" { return "⚡️ 极速零延迟语音" }
            return "Breeze MLX 微切片流式"
        }()
        stateText = "老师正在讲解 · \(trackLabel)"
        startPulse()
        voiceBusy = true
        let effectiveSettings = resolvedVoiceSettings(with: directives)
        speechInput.configureBargeIn(usesExternalPlaybackSource: effectiveSettings.providerTrack != "local_breeze_mlx")
        if persistenceEnabled && voiceReplyMode == .autoHandsFree {
            _ = speechInput.beginBargeInMonitor(localeIdentifier: currentCourse.speechLocale)
        }
        breezeVoice.speak(text: text, settings: effectiveSettings) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.speechInput.endBargeInMonitor()
                self.voiceBusy = false
                self.stopPulse()
                completion()
            }
        }
    }

    private func beginStreamingSpeech(directives: TTSDirectives?, completion: @escaping () -> Void) {
        stopSpeaking()
        speechInput.stopListening()
        pauseConflictingMusicForSpeech()
        status = .speaking
        let trackLabel = voiceSettings.providerTrack == "system_instant" ? "⚡️ 极速零延迟流式" : "Breeze MLX 边想边说流式"
        stateText = "老师正在边想边讲 · \(trackLabel)"
        startPulse()
        voiceBusy = true
        let effectiveSettings = resolvedVoiceSettings(with: directives)
        speechInput.configureBargeIn(usesExternalPlaybackSource: effectiveSettings.providerTrack != "local_breeze_mlx")
        if persistenceEnabled && voiceReplyMode == .autoHandsFree {
            _ = speechInput.beginBargeInMonitor(localeIdentifier: currentCourse.speechLocale)
        }
        breezeVoice.beginStreamingSpeech(settings: effectiveSettings) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.speechInput.endBargeInMonitor()
                self.voiceBusy = false
                self.stopPulse()
                completion()
            }
        }
    }

    private func appendStreamingClause(_ clause: String, directives: TTSDirectives?) {
        let effectiveSettings = resolvedVoiceSettings(with: directives)
        breezeVoice.appendStreamingClause(clause, settings: effectiveSettings)
    }

    private func resolvedVoiceSettings(with directives: TTSDirectives?) -> VoiceSettings {
        var effectiveSettings = voiceSettings
        if let directives {
            effectiveSettings.speechRate = directives.rate
            effectiveSettings.pitchSemitones = directives.pitchSemitones
            effectiveSettings.intonation = directives.intonation
            effectiveSettings.volume = directives.volume
            effectiveSettings.colloquialRewrite = directives.colloquialRewrite
        }
        return effectiveSettings
    }

    func stopSpeaking() {
        speechInput.endBargeInMonitor()
        breezeVoice.cancel()
        voiceBusy = false
        stopPulse()
    }

    private func startPulse() {
        timer?.invalidate()
        tick = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.tick += 0.09
                let wave = (sin(self.tick * 2.1) + sin(self.tick * 3.7) * 0.5 + sin(self.tick * 1.3) * 0.35) / 1.85
                self.pulse = CGFloat(0.5 + 0.5 * wave)
            }
        }
    }

    private func stopPulse() {
        timer?.invalidate()
        timer = nil
        pulse = 0
    }

    // MARK: - Knowledge Map Interactions

    func findNode(id: String, in node: KnowledgeNode) -> KnowledgeNode? {
        if node.id == id { return node }
        for child in node.children {
            if let found = findNode(id: id, in: child) {
                return found
            }
        }
        return nil
    }

    private func speakTutorExplanation(
        speech: String,
        board: [String],
        phaseTitle: String,
        doneStateText: String,
        highlight: [Int] = [],
        strike: [Int] = [],
        emphasis: [String] = [],
        askFollowUp: Bool = false
    ) {
        let context = LessonContext(
            courseID: currentCourse.id,
            courseName: currentCourse.name,
            subjectCategory: currentCourse.category.rawValue,
            stepIndex: stepIndex,
            stepCount: currentSteps.count,
            step: nil,
            visualLines: board,
            studentAnswer: "",
            customQuiz: nil,
            dueWrongQuestionID: activeDueWrongQuestionID,
            useDynamicLLM: false,
            dialogueHistory: Array(sessionMessages.suffix(10)),
            attemptCount: 1,
            masterySummary: buildMasterySummary(),
            materialExcerpt: buildMaterialExcerpt(),
            mode: "explain",
            boardLines: currentBoard,
            recentPartialHits: recentPartialHits,
            recentMissingConcepts: recentMissingConcepts,
            hitHintRungs: hitHintRungs,
            errorGene: currentCourseErrorGene
        )
        let tts = TTSDirectives.from(voiceSettings)
        let rawTurn = LessonTurn(
            kind: .explain,
            speech: speech,
            board: BoardAction(lines: board),
            nextAction: .hold,
            masteryDeltas: [],
            expectedConcepts: [],
            confidence: 1.0,
            tts: tts,
            evidence: ["specialized-module", phaseTitle],
            clearWrongQuestion: false,
            clearCustomQuiz: false,
            advanceDelay: 0.9
        )
        let validated = runtime.guardian.validate(rawTurn, context: context)
        publishBoard(
            lines: validated.board?.lines ?? board,
            highlight: highlight,
            strike: strike,
            emphasis: emphasis,
            snapshotTitle: phaseTitle
        )
        if !validated.speech.isEmpty {
            recordDialogue(role: "tutor", content: validated.speech)
        }
        if persistenceEnabled {
            let ev = LessonRuntimeEvent(
                id: UUID().uuidString,
                timestamp: TutorEventLog.isoString(),
                courseID: currentCourse.id,
                courseName: currentCourse.name,
                stepIndex: stepIndex,
                stepCount: currentSteps.count,
                kind: LessonTurnKind.explain.rawValue,
                policy: "specialized-module",
                accepted: nil,
                confidence: validated.confidence,
                nextAction: validated.nextAction.rawValue,
                speech: validated.speech,
                boardLines: currentBoard,
                expectedConcepts: [],
                evidence: validated.evidence,
                masteryDeltas: [],
                latencyMs: 0,
                fallbackReason: "",
                visualLines: currentBoard,
                studentAnswer: "",
                tts: tts,
                estimatedTokens: 0
            )
            TutorEventLog.append(ev)
        }
        speak(validated.speech, directives: tts) { [weak self] in
            guard let self else { return }
            if askFollowUp {
                self.enterListeningState()
            } else {
                self.status = .idle
                self.stateText = doneStateText
            }
        }
    }

    func explainLabConcept(topic: String, speech: String, board: [String]) {
        cancelPendingInteractions()
        clearCustomQuizState()
        started = true
        awaiting = false
        speakTutorExplanation(
            speech: speech,
            board: board,
            phaseTitle: topic,
            doneStateText: "\(topic)讲解完毕"
        )
    }

    func explainKnowledgeNode(_ node: KnowledgeNode) {
        cancelPendingInteractions()
        started = true
        awaiting = false
        selectedNodeID = node.id
        let board = node.boardLines.isEmpty ? ["知识节点：\(node.title)", node.summary] : node.boardLines
        speakTutorExplanation(
            speech: node.explainSpeech,
            board: board,
            phaseTitle: "knowledge-node:\(node.title)",
            doneStateText: "节点《\(node.title)》精讲完成"
        )
    }

    func quizKnowledgeNode(_ node: KnowledgeNode) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        selectedNodeID = node.id
        activeNodeQuizID = node.id
        customQuestionPrompt = node.quizPrompt
        customExpectedKeywords = node.expectedKeywords
        customRightResponse = "答对啦！关于「\(node.title)」的因果要点抓得很准，我已经把这个节点标记为绿色「已掌握」。"
        customWrongResponse = "差一点点，记住核心词：\(node.expectedKeywords.joined(separator: "、"))。你可以再试一次或让我换个类比讲。"
        customSampleAnswers = ["核心要点包括 \(node.expectedKeywords.joined(separator: " 和 "))，\(node.summary)"]
        currentBoard = ["🎯 节点语音抽查：\(node.title)", "问题：\(node.quizPrompt)"]
        recordDialogue(role: "tutor", content: node.quizPrompt)
        speak(node.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func updateNodeMastery(nodeID: String, to newState: MasteryState) {
        func mutate(_ node: inout KnowledgeNode) {
            if node.id == nodeID {
                node.mastery = newState
                // Round 3: lit / shaky nodes get a real SRS due date so they actually come back.
                if newState == .mastered || newState == .needsReview {
                    let quality = newState == .mastered
                        ? SpacedRepetitionScheduler.quality(hitHintRungs: hitHintRungs)
                        : 0
                    node = SpacedRepetitionScheduler.scheduleNode(node, quality: quality)
                    node.mastery = newState
                }
            }
            for i in node.children.indices {
                mutate(&node.children[i])
            }
        }
        var updated = currentCourse
        mutate(&updated.knowledgeRoot)
        currentCourse = updated
        refreshObsidianGraph()
        persistState()
    }

    var currentCourseErrorGene: [String: Int] {
        errorGeneByCourse[currentCourse.id] ?? [:]
    }

    var topCourseErrorGenes: [(key: String, count: Int)] {
        currentCourseErrorGene
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
            }
            .map { (key: $0.key, count: $0.value) }
    }

    func localizedErrorGeneTitle(_ key: String) -> String {
        ErrorGeneCatalog.localizedTitle(for: key)
    }

    func practiceErrorGene(_ key: String) {
        let title = ErrorGeneCatalog.localizedTitle(for: key)
        let prompt = ErrorGeneCatalog.practicePrompt(for: key, courseName: currentCourse.name)
        let keywords = current.expectedKeywords.isEmpty
            ? currentSteps.flatMap(\.expectedKeywords).prefix(3).map { $0 }
            : current.expectedKeywords
        let resolvedKeywords = keywords.isEmpty ? [currentCourse.name] : keywords
        startLabSocraticQuiz(
            prompt: prompt,
            expectedKeywords: resolvedKeywords,
            rightResponse: "漂亮！把「\(title)」这个常见卡点用反例亲自验证一遍，以后就不容易再踩坑了。",
            wrongResponse: "先把前提条件拿掉或倒过来想一想：如果反着做，哪一步数据/结论会立刻出矛盾？",
            sampleAnswers: ["如果前提条件反过来或缺失，就会触发反例矛盾"],
            board: [
                "🎯 错因专项反例训练 · \(title)",
                "课程：《\(currentCourse.name)》",
                "核心锚点：\(resolvedKeywords.joined(separator: "、"))",
                "任务：说出一个能推翻错误直觉的反例"
            ]
        )
    }

    var suggestedSandboxPredictions: [String] {
        if let planned = planVerifyPredictionsByStep[stepIndex], !planned.isEmpty {
            return planned
        }
        return VerificationSandboxEngine.suggestedPredictions(
            category: currentCourse.category,
            courseName: currentCourse.name,
            topic: current.phase,
            expectedKeywords: activeExpectedKeywords
        )
    }

    struct DynamicPropositionItem: Identifiable {
        let id: String
        let title: String
        let conclusion: String
        let prerequisites: String
        let keywords: [String]
        let sourceLabel: String
    }

    func matchesClassicScenario(courseIDs: [String], keywords: [String]) -> Bool {
        if courseIDs.contains(currentCourse.id) { return true }
        let hay = ([currentCourse.name, current.phase, current.speech]
            + courseMaterials.map { "\($0.name) \($0.content.prefix(1500))" })
            .joined(separator: " ")
            .lowercased()
        return keywords.contains { hay.contains($0.lowercased()) }
    }

    var dynamicCoursePropositions: [DynamicPropositionItem] {
        var items: [DynamicPropositionItem] = []
        var seen = Set<String>()

        for step in currentCourse.steps where !step.speech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleanTitle = step.phase.replacingOccurrences(of: "AI 备课 · ", with: "")
            let key = cleanTitle.lowercased()
            guard seen.insert(key).inserted else { continue }
            let conclusion = step.board.last ?? step.speech
            items.append(DynamicPropositionItem(
                id: "step-\(step.id)-\(items.count)",
                title: cleanTitle,
                conclusion: conclusion,
                prerequisites: step.prerequisiteSpeech.isEmpty ? step.prerequisiteTitle : step.prerequisiteSpeech,
                keywords: step.expectedKeywords.isEmpty ? MaterialPlanner.extractKeywords(from: cleanTitle, contentExcerpt: step.speech) : step.expectedKeywords,
                sourceLabel: "本课步骤"
            ))
            if items.count >= 6 { break }
        }

        for mat in courseMaterials where items.count < 8 {
            let props = MaterialKnowledgeParser.extractKeyPropositions(from: mat.content, limit: 6)
            for prop in props {
                let k = String(prop.prefix(24)).lowercased()
                guard seen.insert(k).inserted else { continue }
                let kws = MaterialPlanner.extractKeywords(from: prop)
                items.append(DynamicPropositionItem(
                    id: "mat-\(mat.name)-\(items.count)",
                    title: String(prop.prefix(28)),
                    conclusion: prop,
                    prerequisites: "来源于导入讲义《\(mat.name)》的核心命题/定义",
                    keywords: kws.isEmpty ? [String(prop.prefix(8))] : kws,
                    sourceLabel: mat.name
                ))
                if items.count >= 8 { break }
            }
        }
        return items
    }

    var materialDerivedVocabCards: [VocabCard] {
        if !currentCourse.vocabItems.isEmpty {
            return currentCourse.vocabItems
        }
        var cards: [VocabCard] = []
        var seen = Set<String>()
        for mat in courseMaterials {
            let candidates = MaterialKnowledgeParser.extractVocabCandidates(from: mat.content, limit: 12)
            for item in candidates {
                let key = item.term.lowercased()
                guard seen.insert(key).inserted else { continue }
                cards.append(VocabCard(
                    id: "mat-vocab-\(cards.count)",
                    word: item.term,
                    phonetic: "教材抽词",
                    pos: "核心词条",
                    meaning: item.context.isEmpty ? "出现在《\(mat.name)》中的关键术语" : item.context,
                    rootNote: "来源资料：《\(mat.name)》",
                    exampleEn: item.context.isEmpty ? item.term : item.context,
                    exampleZh: "试着用自己的话解释「\(item.term)」在这段上下文里的精确含义。",
                    explainSpeech: "我们来看你资料《\(mat.name)》里的关键术语 \(item.term)。\(item.context)",
                    quizPrompt: "不看下面上下文，用自己的话说说「\(item.term)」在本课资料里指的是什么，以及它用在什么边界？",
                    expectedKeywords: [item.term],
                    mastered: false
                ))
                if cards.count >= 12 { break }
            }
            if cards.count >= 12 { break }
        }
        return cards
    }

    /// Knowledge nodes whose spaced-repetition due date has arrived (full `KnowledgeNode`s with `expectedKeywords`).
    var dueKnowledgeNodes: [KnowledgeNode] {
        currentCourse.dueKnowledgeNodes()
    }

    func cycleNodeMastery(nodeID: String) {
        guard let node = findNode(id: nodeID, in: currentCourse.knowledgeRoot) else { return }
        let next: MasteryState
        switch node.mastery {
        case .unlearned: next = .needsReview
        case .needsReview: next = .mastered
        case .mastered: next = .unlearned
        }
        updateNodeMastery(nodeID: nodeID, to: next)
        toast("节点状态已更新为：\(next.rawValue)")
    }

    func knowledgeStats() -> (mastered: Int, review: Int, unlearned: Int) {
        var m = 0, r = 0, u = 0
        func walk(_ node: KnowledgeNode) {
            switch node.mastery {
            case .mastered: m += 1
            case .needsReview: r += 1
            case .unlearned: u += 1
            }
            node.children.forEach(walk)
        }
        walk(currentCourse.knowledgeRoot)
        return (m, r, u)
    }

    // MARK: - English & Music Specialized Interactions

    func speakVocab(_ card: VocabCard) {
        cancelPendingInteractions()
        started = true
        awaiting = false
        let board = ["🇬🇧 单词精讲：\(card.word) \(card.phonetic)", "释义：\(card.meaning)", "词根记忆：\(card.rootNote)", "例句：\(card.exampleEn)"]
        speakTutorExplanation(
            speech: card.explainSpeech,
            board: board,
            phaseTitle: "vocab:\(card.word)",
            doneStateText: "单词《\(card.word)》讲解完毕"
        )
    }

    func quizVocab(_ card: VocabCard) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        activeVocabQuizID = card.id
        customQuestionPrompt = card.quizPrompt
        customExpectedKeywords = card.expectedKeywords
        customRightResponse = "非常准确！\(card.word) 的词根和语境含义你已经掌握了。"
        customWrongResponse = "再记一下：\(card.word) 的意思是「\(card.meaning)」，词根拆解是 \(card.rootNote)。"
        customSampleAnswers = ["意思是 \(card.expectedKeywords.joined(separator: "，"))"]
        currentBoard = ["🎯 单词语音抽查：\(card.word) \(card.phonetic)", card.quizPrompt]
        recordDialogue(role: "tutor", content: card.quizPrompt)
        speak(card.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func toggleVocabMastered(_ cardID: String) {
        var updated = currentCourse
        if let idx = updated.vocabItems.firstIndex(where: { $0.id == cardID }) {
            updated.vocabItems[idx].mastered.toggle()
            currentCourse = updated
        }
    }

    func speakEnglishParagraph(_ para: EnglishParagraph) {
        cancelPendingInteractions()
        started = true
        awaiting = false
        let board = ["📖 外刊段落精析：", para.en, "", para.grammarNote]
        speakTutorExplanation(
            speech: para.explainSpeech,
            board: board,
            phaseTitle: "english-reading",
            doneStateText: "外刊段落带读完成"
        )
    }

    func quizEnglishParagraph(_ para: EnglishParagraph) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        customQuestionPrompt = para.quizPrompt
        customExpectedKeywords = para.expectedKeywords
        customRightResponse = "回答得很到位！你已经把这段外刊长难句的逻辑支点抓住了。"
        customWrongResponse = "提示一下：注意段落里的对比词和关键词 \(para.expectedKeywords.joined(separator: " / "))。"
        customSampleAnswers = ["核心是 \(para.expectedKeywords.joined(separator: "、"))"]
        currentBoard = ["📖 外刊语音抽查：", para.quizPrompt]
        recordDialogue(role: "tutor", content: para.quizPrompt)
        speak(para.quizPrompt) { [weak self] in
            self?.enterListeningState()
        }
    }

    func playAndExplainChord(_ chord: MusicChordItem) {
        cancelPendingInteractions()
        started = true
        awaiting = false
        musicSynth.playChord(frequencies: chord.frequencies, duration: 1.3)
        let board = ["🎵 乐理与听辨：\(chord.name)", "音名：\(chord.notesLabel) | 简谱：\(chord.jianpu)", chord.staffNote, "听感色彩：\(chord.colorTag)"]
        currentBoard = board
        scheduleDelayedSpeech(0.6) { [weak self] in
            self?.speakTutorExplanation(
                speech: chord.explainSpeech,
                board: board,
                phaseTitle: "music-chord:\(chord.name)",
                doneStateText: "和弦试听与讲解完成"
            )
        }
    }

    func quizChord(_ chord: MusicChordItem) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        musicSynth.playChord(frequencies: chord.frequencies, duration: 1.2)
        customQuestionPrompt = chord.quizPrompt
        customExpectedKeywords = chord.expectedKeywords
        customRightResponse = "耳朵真准！\(chord.name) 的构成音和色彩特点完全答对了。"
        customWrongResponse = "再听一次：\(chord.name) 的简谱构成是 \(chord.jianpu)，色彩是 \(chord.colorTag)。"
        customSampleAnswers = ["简谱是 \(chord.jianpu)，色彩特点是 \(chord.colorTag)"]
        currentBoard = ["🎹 和弦听辨抽查：\(chord.name)", chord.quizPrompt]
        recordDialogue(role: "tutor", content: chord.quizPrompt)
        scheduleDelayedSpeech(0.6) { [weak self] in
            self?.speak(chord.quizPrompt) { [weak self] in
                self?.enterListeningState()
            }
        }
    }

    func coachSongPhrase(_ phrase: SongPhraseItem) {
        cancelPendingInteractions()
        clearCustomQuizState()
        lastTurnFeedback = nil
        currentQuestionAttemptCount = 0
        activeQuestionKey = ""
        started = true
        let notes = phrase.melody.map { ($0.freq, $0.duration) }
        musicSynth.playMelody(notes: notes)
        let totalMelodyTime = phrase.melody.reduce(0.0) { $0 + $1.duration }
        customQuestionPrompt = "\(phrase.explainSpeech) \(phrase.practicePrompt)"
        customExpectedKeywords = ["换气", "气息", "跟唱", "节拍", "音高", "节奏", "拍", "旋律"]
        customRightResponse = "这一句 \(phrase.barRange) 的音高走向和换气节点把握得不错，我们继续练下一句。"
        customWrongResponse = "再留意一下换气点：\(phrase.breathNote)。先慢拍跟唱一遍，并告诉我你哪里需要换气或稳拍。"
        customSampleAnswers = ["已跟唱 \(phrase.barRange)，长音后及时换气"]
        currentBoard = ["🎤 视唱跟练：\(phrase.barRange)", "简谱：\(phrase.jianpu)", "歌词：\(phrase.lyrics)", phrase.breathNote]
        recordDialogue(role: "tutor", content: phrase.explainSpeech)
        scheduleDelayedSpeech(min(2.2, totalMelodyTime)) { [weak self] in
            self?.speak(phrase.explainSpeech) { [weak self] in
                self?.enterListeningState()
            }
        }
    }

    // MARK: - Import Materials, Auto Knowledge Graph & Exports

    func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = []
        panel.message = "选择讲义(.md/.txt/.pdf)或代码文件，系统将自动提取知识点生成思维导图"
        guard panel.runModal() == .OK else { return }
        importMaterialURLs(panel.urls)
    }

    func importMaterialURLs(_ urls: [URL], onPlanCompleted: (() -> Void)? = nil) {
        var lastAddedNodeID = currentCourse.knowledgeRoot.id
        var importedCount = 0
        var needsOCRNames: [String] = []
        var lastPlanPayload: (name: String, text: String, chapters: [PreparedChapter])? = nil

        for url in urls {
            let name = url.lastPathComponent
            let extraction = MaterialKnowledgeParser.extract(from: url)
            if extraction.needsOCR {
                needsOCRNames.append(name)
                var updated = currentCourse
                if !updated.resources.contains(where: { $0.name == name }) {
                    updated.resources.append(ResourceItem(
                        name: name,
                        kind: "扫描件 PDF",
                        note: "扫描件需 OCR，已保留原文未切分（未强制生成占位步骤）"
                    ))
                    currentCourse = updated
                    persistState()
                }
                continue
            }
            let rawText = extraction.text
            guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                toast("《\(name)》未能读取到有效文本（仅支持文本/代码/可选中文字的 PDF）")
                continue
            }
            let chapters = MaterialKnowledgeParser.deriveChapters(fileName: name, content: rawText)
            let material = PreparedCourseMaterial(name: name, content: rawText, chapters: chapters)
            let ocrNote = extraction.ocrApplied ? " · Vision OCR (\(extraction.ocrPageCount) 页)" : ""
            appendMaterial(material, toastText: "已解析《\(name)》· \(chapters.count) 章\(ocrNote)，等待你选开课起点")
            if extraction.ocrApplied {
                toast("已通过 Apple Vision OCR 离线识别《\(name)》\(extraction.ocrPageCount) 页文字")
            }
            if extraction.truncatedForBudget {
                toast("《\(name)》超出 400k 字符预算，已按预算截断并记录标记")
            }
            lastPlanPayload = (name, rawText, chapters)
            lastAddedNodeID = currentCourse.knowledgeRoot.children.last?.id ?? currentCourse.knowledgeRoot.id
            importedCount += 1
        }

        if !needsOCRNames.isEmpty {
            toast("扫描件需 OCR，已保留原文未切分（\(needsOCRNames.joined(separator: "、"))）")
        }
        guard importedCount > 0 else {
            onPlanCompleted?()
            return
        }
        selectedNodeID = lastAddedNodeID
        if isCourseReady {
            showingCourseSetup = false
            activeModule = .files
        }
        toast("已导入 \(importedCount) 份资料并解析章节 · 请在准备台选择起点")

        // Round 3/4: ask the backend for a real lesson plan (falls back silently to templates).
        if let payload = lastPlanPayload {
            requestAndApplyLessonPlan(
                fileName: payload.name,
                text: payload.text,
                chapters: payload.chapters,
                onCompleted: { _ in onPlanCompleted?() }
            )
        } else {
            onPlanCompleted?()
        }
    }

    @Published private(set) var lessonPlanBadge: String = ""
    @Published private(set) var lessonPlanDegraded: Bool = false

    /// Calls `POST /v1/lesson/plan` and maps the returned steps onto `LessonStep`s.
    /// When `agentTurnEndpoint` is unset (e.g. user selected a cloud preset `llmEndpoint`),
    /// falls back to the managed local gateway (`127.0.0.1:8787`) and boots it on demand.
    func requestAndApplyLessonPlan(
        fileName: String,
        text: String,
        chapters: [PreparedChapter],
        allowManagedFallback: Bool = false,
        onCompleted: ((Bool) -> Void)? = nil
    ) {
        let rawTurn = voiceSettings.agentTurnEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultSettings = VoiceSettings()
        let trimmedLLM = voiceSettings.llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomCloudLLM = !trimmedLLM.isEmpty && trimmedLLM != defaultSettings.llmEndpoint
        let hasAnyKey = !voiceSettings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !voiceSettings.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let shouldAttemptPlanner = !rawTurn.isEmpty
            || allowManagedFallback
            || voiceSettings.lessonProviderMode == .remoteAgent
            || hasCustomCloudLLM
            || hasAnyKey

        guard shouldAttemptPlanner else {
            lessonPlanBadge = ""
            lessonPlanDegraded = false
            onCompleted?(false)
            return
        }

        let effectiveTurnString = rawTurn.isEmpty ? TutorBackendServer.defaultTurnEndpoint : rawTurn
        guard let turnURL = URL(string: effectiveTurnString),
              isSecureOrLoopback(turnURL) else {
            lessonPlanBadge = ""
            lessonPlanDegraded = false
            onCompleted?(false)
            return
        }
        let resolvedPlanURL: URL? = {
            if effectiveTurnString.contains("/v1/lesson/turn") {
                return URL(string: effectiveTurnString.replacingOccurrences(of: "/v1/lesson/turn", with: "/v1/lesson/plan"))
            }
            if turnURL.path.isEmpty || turnURL.path == "/" {
                return turnURL.appendingPathComponent("v1/lesson/plan")
            }
            return nil
        }()
        guard let planURL = resolvedPlanURL,
              planURL.path.contains("/v1/lesson/plan") else {
            lessonPlanBadge = ""
            lessonPlanDegraded = false
            onCompleted?(false)
            return
        }

        let targetCourseID = currentCourse.id
        let settingsSnapshot = voiceSettings
        let sectionTitles = chapters.flatMap { $0.sections }
        let sectionExcerpts = Self.buildSectionExcerpts(text: text, chapters: chapters)
        let maxSteps = min(12, max(2, sectionTitles.isEmpty ? chapters.count : sectionTitles.count))
        let payload: [String: Any] = [
            "course_id": targetCourseID,
            "course_name": currentCourse.name,
            "subject_category": currentCourse.category.rawValue,
            "material_title": fileName,
            "material_excerpt": String(text.prefix(6000)),
            "sections": sectionExcerpts,
            "section_titles": Array(sectionTitles.prefix(24)),
            "max_steps": maxSteps
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            lessonPlanBadge = ""
            lessonPlanDegraded = false
            onCompleted?(false)
            return
        }

        lessonPlanBadge = "AI 备课中…"

        let dispatchPlanRequest: () -> Void = { [weak self] in
            guard let self else {
                onCompleted?(false)
                return
            }
            var req = URLRequest(url: planURL, timeoutInterval: 15.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let token = TutorBackendServer.shared.authToken(for: planURL, explicitSessionToken: settingsSnapshot.sessionToken)
            if !token.isEmpty && isSecureOrLoopback(planURL) {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = bodyData

            URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
                Task { @MainActor [weak self] in
                    guard let self else {
                        onCompleted?(false)
                        return
                    }
                    guard self.currentCourse.id == targetCourseID else {
                        onCompleted?(false)
                        return
                    }
                    guard error == nil,
                          (response as? HTTPURLResponse)?.statusCode == 200,
                          let data,
                          let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let rawSteps = decoded["steps"] as? [[String: Any]],
                          !rawSteps.isEmpty else {
                        self.lessonPlanBadge = ""
                        self.lessonPlanDegraded = false
                        onCompleted?(false)
                        return
                    }
                    let degraded = (decoded["degraded"] as? Bool) ?? false
                    let topPrerequisites = (decoded["prerequisite_chain"] as? [[String: Any]]) ?? []
                    self.lessonPlanDegraded = degraded
                    let mapped = self.mapPlanSteps(
                        rawSteps,
                        topPrerequisites: topPrerequisites,
                        chapterTitles: chapters.map(\.title),
                        degraded: degraded
                    )
                    guard !mapped.isEmpty else {
                        self.lessonPlanBadge = ""
                        self.lessonPlanDegraded = false
                        onCompleted?(false)
                        return
                    }
                    var updated = self.currentCourse
                    updated.steps = mapped
                    self.currentCourse = updated
                    self.lessonPlanBadge = degraded ? "AI 备课 · 规则降级" : "AI 备课 · LLM"
                    self.toast(degraded
                        ? "已生成 \(mapped.count) 步规则版备课计划（LLM 不可用）"
                        : "已生成 \(mapped.count) 步 AI 备课计划")
                    onCompleted?(true)
                }
            }.resume()
        }

        if TutorBackendServer.isManagedLoopbackURL(planURL) {
            TutorBackendServer.shared.whenReady(endpointURL: turnURL, settings: settingsSnapshot) { status in
                Task { @MainActor in
                    guard status.healthy else {
                        self.lessonPlanBadge = ""
                        self.lessonPlanDegraded = false
                        onCompleted?(false)
                        return
                    }
                    dispatchPlanRequest()
                }
            }
        } else {
            dispatchPlanRequest()
        }
    }

    private static func buildSectionExcerpts(text: String, chapters: [PreparedChapter]) -> [[String: String]] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let titles = chapters.flatMap { ch in
            ch.sections.isEmpty ? [ch.title] : ch.sections
        }
        guard !titles.isEmpty else {
            return [["title": "正文摘要", "excerpt": String(trimmed.prefix(1200))]]
        }

        var items: [[String: String]] = []
        let limitedTitles = Array(titles.prefix(16))
        let totalLen = trimmed.count
        for (idx, title) in limitedTitles.enumerated() {
            let excerpt: String
            if let match = trimmed.range(of: title) {
                let end = trimmed.index(match.lowerBound, offsetBy: min(450, trimmed.distance(from: match.lowerBound, to: trimmed.endIndex)))
                excerpt = String(trimmed[match.lowerBound..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                let startOffset = min(max(0, totalLen - 1), (idx * totalLen) / max(1, limitedTitles.count))
                let start = trimmed.index(trimmed.startIndex, offsetBy: startOffset)
                let end = trimmed.index(start, offsetBy: min(420, trimmed.distance(from: start, to: trimmed.endIndex)))
                excerpt = String(trimmed[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !excerpt.isEmpty {
                items.append(["title": title, "excerpt": excerpt])
            }
        }
        return items
    }

    /// Maps backend plan steps onto the app's `LessonStep` model, alternating explain/ask.
    private func mapPlanSteps(
        _ rawSteps: [[String: Any]],
        topPrerequisites: [[String: Any]],
        chapterTitles: [String],
        degraded: Bool
    ) -> [LessonStep] {
        let modeNote = degraded ? "规则降级版备课" : "AI 备课"
        var steps: [LessonStep] = []
        var stepPredictions: [Int: [String]] = [:]
        for (idx, raw) in rawSteps.enumerated() {
            let verifyPredictions = ((raw["verify_predictions"] as? [String]) ?? (raw["verifyPredictions"] as? [String]) ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !verifyPredictions.isEmpty {
                stepPredictions[idx] = Array(verifyPredictions.prefix(3))
            }
            let title = (raw["title"] as? String) ?? "第 \(idx + 1) 步"
            let goal = (raw["goal"] as? String) ?? ""
            let explainSeed = (raw["explain_seed"] as? String) ?? (raw["explainSeed"] as? String) ?? ""
            let probe = (raw["probe_question"] as? String) ?? (raw["probeQuestion"] as? String) ?? ""
            let keyConcepts = (raw["key_concepts"] as? [String]) ?? (raw["keyConcepts"] as? [String]) ?? []
            let wrongAnswers = (raw["common_wrong_answers"] as? [String]) ?? []
            let verifyAction = (raw["verify_action"] as? String) ?? ""
            let stepNodeID = (raw["node_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            let stepPrereqList = raw["prerequisite_chain"] as? [[String: Any]] ?? []
            let matchedTopPrereq: [String: Any]? = {
                if let stepNodeID, !stepNodeID.isEmpty,
                   let match = topPrerequisites.first(where: { ($0["node_id"] as? String) == stepNodeID }) {
                    return match
                }
                if idx < topPrerequisites.count {
                    return topPrerequisites[idx]
                }
                return topPrerequisites.first
            }()
            let prereqObj = stepPrereqList.first ?? matchedTopPrereq
            let prereqNodeID = (prereqObj?["node_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let prereqLabel = (prereqObj?["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let prereqWhy = (prereqObj?["why_needed"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            let resolvedNodeID: String? = {
                if let stepNodeID, !stepNodeID.isEmpty { return stepNodeID }
                if let prereqNodeID, !prereqNodeID.isEmpty { return prereqNodeID }
                return ObsidianVaultService.findKnowledgeNode(matching: title, in: currentCourse.knowledgeRoot)?.id
            }()

            let rawMode = (raw["mode"] as? String) ?? (idx % 2 == 0 ? "explain" : "ask")
            let mode = (rawMode == "ask") ? "ask" : "speak"

            let speech: String
            if mode == "ask" {
                speech = probe.isEmpty ? "先别急着记结论：\(goal.isEmpty ? title : goal)" : probe
            } else {
                speech = explainSeed.isEmpty ? "我们用一小段把「\(title)」讲透：\(goal)" : explainSeed
            }

            let board: [String] = [
                "🎯 \(title)",
                goal.isEmpty ? "目标：讲清这一点的因果链与边界" : "目标：\(goal)",
                keyConcepts.isEmpty ? "关键概念：\(title)" : "关键概念：\(keyConcepts.joined(separator: "、"))",
                verifyAction.isEmpty ? "验证：先口头预测，再看结果" : "验证：\(verifyAction)"
            ]

            let resolvedPrereqTitle = (prereqLabel?.isEmpty == false ? prereqLabel! : (chapterTitles.first ?? "前置脉络"))
            let resolvedPrereqSpeech = (prereqWhy?.isEmpty == false
                ? prereqWhy!
                : "先确认「\(resolvedPrereqTitle)」的前置条件与定义边界，再往后推导。")

            steps.append(LessonStep(
                id: idx,
                phase: "AI 备课 · \(title)",
                speech: speech,
                analogySpeech: "把「\(title)」放进一个具体场景：如果前提条件变了，结论会怎么变？",
                prerequisiteTitle: resolvedPrereqTitle,
                prerequisiteSpeech: resolvedPrereqSpeech,
                caption: "由资料《\(chapterTitles.first ?? "资料")》AI 备课后自动编排 · \(modeNote)",
                board: board,
                mode: mode,
                expectedKeywords: keyConcepts,
                sampleVoiceAnswers: keyConcepts.isEmpty ? [] : ["核心是 \(keyConcepts.joined(separator: "、"))"],
                rightResponse: "抓得很准！「\(title)」这一点的因果链你已经能自己讲通了。",
                wrongResponse: wrongAnswers.first.map { "常见误区是「\($0)」，再顺着前提条件重新推一遍？" }
                    ?? "方向接近了，再把前提条件和最终结果连起来说一遍。",
                linkedNodeID: resolvedNodeID,
                sourceExcerpt: goal
            ))
        }
        planVerifyPredictionsByStep = stepPredictions
        return steps
    }

    func generateLessonFromKnowledgeMap() {
        let root = currentCourse.knowledgeRoot
        guard !root.children.isEmpty else {
            toast("当前导图暂无分支节点")
            return
        }
        // Adaptive ordering: prioritize needsReview/unlearned branches before already mastered ones
        let leaves = root.children.sorted { lhs, rhs in
            let rank: (MasteryState) -> Int = { state in
                switch state {
                case .needsReview: return 0
                case .unlearned: return 1
                case .mastered: return 2
                }
            }
            return rank(lhs.mastery) < rank(rhs.mastery)
        }
        var newSteps: [LessonStep] = []
        for (idx, branch) in leaves.enumerated() {
            newSteps.append(
                LessonStep(
                    id: idx * 2,
                    phase: "导图精讲 #\(idx + 1)",
                    speech: branch.explainSpeech,
                    analogySpeech: "把这个考点放到具体场景里看：\(branch.summary)",
                    prerequisiteTitle: "前置脉络：\(root.title)",
                    prerequisiteSpeech: root.explainSpeech,
                    caption: "由「知识点梳理」导图节点《\(branch.title)》自动编排。",
                    board: branch.boardLines.isEmpty ? ["导图节点：\(branch.title)", branch.summary] : branch.boardLines,
                    mode: "speak",
                    expectedKeywords: [],
                    sampleVoiceAnswers: [],
                    rightResponse: "",
                    wrongResponse: "",
                    linkedNodeID: branch.id,
                    sourceExcerpt: branch.summary
                )
            )
            newSteps.append(
                LessonStep(
                    id: idx * 2 + 1,
                    phase: "节点抽查 #\(idx + 1)",
                    speech: branch.quizPrompt,
                    analogySpeech: "提示关键词：\(branch.expectedKeywords.joined(separator: "、"))",
                    prerequisiteTitle: "判分标准",
                    prerequisiteSpeech: branch.summary,
                    caption: "回答正确后将自动点亮导图节点。",
                    board: ["🎯 导图节点抽查：\(branch.title)", "问题：\(branch.quizPrompt)"],
                    mode: "ask",
                    expectedKeywords: branch.expectedKeywords,
                    sampleVoiceAnswers: ["核心在于 \(branch.expectedKeywords.joined(separator: "，"))，即 \(branch.summary)"],
                    rightResponse: "回答正确！节点《\(branch.title)》已掌握，我们进入下一个导图分支。",
                    wrongResponse: "先记住关键词 \(branch.expectedKeywords.joined(separator: "、"))，课后可以在导图里单点复盘。",
                    linkedNodeID: branch.id,
                    sourceExcerpt: branch.summary
                )
            )
        }
        var updated = currentCourse
        updated.steps = newSteps
        currentCourse = updated
        startFromBeginning = true
        activeModule = .current
        startLesson(rebuildFromMaterials: false)
        toast("已按薄弱度优先级生成 \(newSteps.count) 步一对一互动语音课！")
    }

    /// Generates an Obsidian-compatible post-class Markdown diagnostic archive including dialogue trace.
    func buildStudyReportMarkdown(date: Date = Date()) -> String {
        let stats = knowledgeStats()
        let dateStr = String(ISO8601DateFormatter().string(from: date).prefix(10))
        let wrongLines = currentCourse.wrongQuestions.isEmpty
            ? "- 暂无待回访错题"
            : currentCourse.wrongQuestions.map {
                "- [\($0.resolved ? "x" : " ")] **\($0.code)** (\($0.scheduleBadge))：\($0.question)\n  - 判分因果链：\($0.gradingCriteria)"
            }.joined(separator: "\n")
        let dialogueLines = sessionMessages.isEmpty
            ? "- 本次尚未开展对话记录"
            : sessionMessages.suffix(16).map { entry in
                let speaker = entry.role == "tutor" ? "**同桌老师**" : "**我**"
                return "- \(speaker)：\(entry.content)"
            }.joined(separator: "\n")
        let boardChain: String = {
            if boardSnapshots.isEmpty {
                return currentBoard.isEmpty ? "（本次课堂暂无板书内容）" : currentBoard.joined(separator: "\n")
            }
            return boardSnapshots.map { snap in
                "### \(snap.title)\n```text\n\(snap.lines.joined(separator: "\n"))\n```"
            }.joined(separator: "\n\n")
        }()
        return """
        # 同桌老师 · 课后一对一学习报告 (\(dateStr))

        - **学科课程**：\(currentCourse.name)
        - **课程主线**：\(currentCourse.subtitle)
        - **知识导图掌握度**：已掌握 \(stats.mastered) 个 / 待清 \(stats.review) 个 / 未学 \(stats.unlearned) 个
        - **本课板书推导步数**：\(max(boardSnapshots.count, currentBoard.isEmpty ? 0 : 1))

        ## 1. 学习成果归属认领 (Ownership Claim)
        - **学生独立完成 / 亲手实践**：\(currentCourse.ownership.studentClaimedWork)
        - **老师提供脚手架 / 验证工具**：\(currentCourse.ownership.tutorScaffoldedWork)

        ## 2. 1 / 3 / 7 天错题回访队列
        \(wrongLines)

        ## 3. 一对一课堂对话摘录
        \(dialogueLines)

        ## 4. 完整板书推导链（按课堂步骤留存）
        \(boardChain)
        """
    }

    func exportStudyReportMarkdown() {
        let dateStr = String(ISO8601DateFormatter().string(from: Date()).prefix(10))
        let md = buildStudyReportMarkdown()

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(currentCourse.name)-学习报告-\(dateStr).md"
        panel.message = "导出标准 Markdown 课后学习档案"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? md.write(to: url, atomically: true, encoding: .utf8)
        toast("已导出 Markdown 学习档案：\(url.lastPathComponent)")
    }

    // MARK: - Built-in Markdown Notes Workspace & Relationship Graph

    func refreshObsidianGraph() {
        let snapshot = ObsidianVaultService.buildGraphSnapshot(
            for: currentCourse,
            materials: courseMaterials,
            vaultPath: obsidianVaultPath,
            errorGene: currentCourseErrorGene
        )
        graphSnapshot = snapshot
        let loadedNotes = ObsidianVaultService.loadCourseNotes(
            for: currentCourse,
            materials: courseMaterials,
            dialogue: sessionMessages,
            boardLines: currentBoard,
            summary: lastSessionSummary,
            ownership: currentCourse.ownership,
            vaultPath: obsidianVaultPath,
            snapshot: snapshot,
            writeIfMissing: persistenceEnabled
        )
        builtInNotes = loadedNotes

        if noteScopeAllCourses || activeModule == .knowledgeMap || !globalGraphSnapshot.nodes.isEmpty {
            refreshGlobalVaultData(writeIfMissing: persistenceEnabled)
        }

        if !isEditingBuiltInNote {
            let pool = displayedNotes
            if let matched = pool.first(where: { $0.id == selectedBuiltInNoteID }) {
                builtInNoteDraftTitle = matched.title
                builtInNoteDraftContent = matched.content
            } else if let preferred = loadedNotes.first(where: { $0.category == .dailyReview }) ?? pool.first {
                selectedBuiltInNoteID = preferred.id
                builtInNoteDraftTitle = preferred.title
                builtInNoteDraftContent = preferred.content
            }
        }
    }

    func refreshGlobalVaultData(writeIfMissing: Bool? = nil) {
        let shouldWrite = writeIfMissing ?? persistenceEnabled
        globalGraphSnapshot = ObsidianVaultService.buildAllCoursesGraph(
            courses: courses,
            materialsByCourse: materialsByCourse,
            vaultPath: obsidianVaultPath,
            errorGeneByCourse: errorGeneByCourse
        )
        allCoursesNotes = ObsidianVaultService.loadAllNotesAcrossCourses(
            courses: courses,
            materialsByCourse: materialsByCourse,
            vaultPath: obsidianVaultPath,
            writeIfMissing: shouldWrite
        )
    }

    func selectBuiltInNote(_ id: String) {
        guard let matched = displayedNotes.first(where: { $0.id == id })
            ?? builtInNotes.first(where: { $0.id == id })
            ?? allCoursesNotes.first(where: { $0.id == id }) else { return }
        selectedBuiltInNoteID = matched.id
        builtInNoteDraftTitle = matched.title
        builtInNoteDraftContent = matched.content
        isEditingBuiltInNote = false
    }

    func saveBuiltInNoteDraft() {
        let existing = (displayedNotes + builtInNotes + allCoursesNotes).first(where: { $0.id == selectedBuiltInNoteID })
        let fallbackTitle = existing?.title ?? "概念双链卡-\(builtInNotes.filter { $0.category == .conceptCard }.count + 1)"
        let titleToSave = builtInNoteDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? fallbackTitle
            : builtInNoteDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldWriteDisk = persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
        do {
            let saved = try ObsidianVaultService.saveBuiltInNote(
                title: titleToSave,
                content: builtInNoteDraftContent,
                existingFilePath: existing?.filePath,
                course: currentCourse,
                vaultPath: obsidianVaultPath,
                writeToDisk: shouldWriteDisk
            )
            selectedBuiltInNoteID = saved.id
            isEditingBuiltInNote = false
            if shouldWriteDisk {
                refreshObsidianGraph()
            } else {
                if let idx = builtInNotes.firstIndex(where: { $0.id == existing?.id || $0.id == saved.id }) {
                    builtInNotes[idx] = saved
                } else {
                    builtInNotes.append(saved)
                }
            }
            builtInNoteDraftTitle = saved.title
            builtInNoteDraftContent = saved.content
            toast("已保存笔记《\(saved.title).md》· \(saved.wikiLinks.count) 条 [[双链]] 已同步到图谱")
        } catch {
            toast("保存笔记失败：\(error.localizedDescription)")
        }
    }

    @discardableResult
    func createNewBuiltInNote(title: String? = nil, linkedNode: KnowledgeNode? = nil, blankTemplate: Bool = false) -> BuiltInStudyNote? {
        let baseTitle: String
        if let rawTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTitle.isEmpty {
            baseTitle = rawTitle
        } else if let linkedNode {
            baseTitle = "\(linkedNode.title.replacingOccurrences(of: "📄 ", with: ""))-双链精记"
        } else {
            let cardCount = builtInNotes.filter { $0.category == .conceptCard }.count + 1
            baseTitle = "概念双链卡-\(cardCount)"
        }
        let template = blankTemplate
            ? ObsidianVaultService.blankNoteMarkdown(title: baseTitle, course: currentCourse)
            : ObsidianVaultService.defaultConceptNoteMarkdown(
                title: baseTitle,
                course: currentCourse,
                linkedNode: linkedNode
            )
        let shouldWriteDisk = persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
        do {
            let created = try ObsidianVaultService.saveBuiltInNote(
                title: baseTitle,
                content: template,
                existingFilePath: nil,
                course: currentCourse,
                vaultPath: obsidianVaultPath,
                writeToDisk: shouldWriteDisk
            )
            selectedBuiltInNoteID = created.id
            builtInNoteDraftTitle = created.title
            builtInNoteDraftContent = created.content
            isEditingBuiltInNote = true
            if shouldWriteDisk {
                refreshObsidianGraph()
            } else {
                builtInNotes.append(created)
            }
            toast("已新建 Markdown 笔记《\(created.title).md》，可用 [[WikiLink]] 建立关系图谱连线")
            return created
        } catch {
            toast("新建笔记失败：\(error.localizedDescription)")
            return nil
        }
    }

    func deleteBuiltInNote(_ note: BuiltInStudyNote) {
        do {
            try ObsidianVaultService.deleteBuiltInNote(at: note.filePath)
            builtInNotes.removeAll { $0.id == note.id }
            allCoursesNotes.removeAll { $0.id == note.id }
            if selectedBuiltInNoteID == note.id {
                isEditingBuiltInNote = false
                if let next = displayedNotes.first ?? builtInNotes.first {
                    selectBuiltInNote(next.id)
                } else {
                    selectedBuiltInNoteID = ""
                    builtInNoteDraftTitle = ""
                    builtInNoteDraftContent = ""
                }
            }
            refreshObsidianGraph()
            toast("已删除笔记：\(note.title).md")
        } catch {
            toast("删除笔记失败：\(error.localizedDescription)")
        }
    }

    func importMarkdownNotesFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        var allowed: [UTType] = [.plainText]
        if let mdType = UTType(filenameExtension: "md") {
            allowed.insert(mdType, at: 0)
        }
        panel.allowedContentTypes = allowed
        panel.prompt = "导入到内置笔记库"
        panel.message = "选择一个或多个本地 .md 文件导入到当前课程《\(currentCourse.name)》的内置笔记库"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        do {
            let imported = try ObsidianVaultService.importMarkdownFiles(
                from: panel.urls,
                into: currentCourse,
                vaultPath: obsidianVaultPath,
                writeToDisk: persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
            )
            refreshObsidianGraph()
            if let first = imported.first {
                selectBuiltInNote(first.id)
            }
            toast("已导入 \(imported.count) 篇 .md 笔记并建立关系图谱索引")
        } catch {
            toast("导入 Markdown 失败：\(error.localizedDescription)")
        }
    }

    func exportBuiltInNoteToMarkdownFile(_ note: BuiltInStudyNote) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(note.title).md"
        panel.message = "导出当前笔记为独立的标准 .md 文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = (activeBuiltInNote?.id == note.id && isEditingBuiltInNote) ? builtInNoteDraftContent : note.content
            try content.write(to: url, atomically: true, encoding: .utf8)
            toast("已导出：\(url.lastPathComponent)")
        } catch {
            toast("导出 .md 失败：\(error.localizedDescription)")
        }
    }

    func toggleMarkdownCheckbox(lineIndex: Int) {
        guard let current = activeBuiltInNote else { return }
        let updated = ObsidianVaultService.toggleTaskCheckbox(in: current.content, lineIndex: lineIndex)
        guard updated != current.content else { return }
        builtInNoteDraftTitle = current.title
        builtInNoteDraftContent = updated
        let shouldWriteDisk = persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
        do {
            let saved = try ObsidianVaultService.saveBuiltInNote(
                title: current.title,
                content: updated,
                existingFilePath: current.filePath,
                course: currentCourse,
                vaultPath: obsidianVaultPath,
                writeToDisk: shouldWriteDisk
            )
            selectedBuiltInNoteID = saved.id
            if shouldWriteDisk {
                refreshObsidianGraph()
            } else if let idx = builtInNotes.firstIndex(where: { $0.id == current.id }) {
                builtInNotes[idx] = saved
            }
        } catch {
            toast("更新待办复选框失败：\(error.localizedDescription)")
        }
    }

    func linkUnlinkedMention(inSourcePath sourcePath: String, targetTitle: String, lineNumber: Int) {
        guard !sourcePath.isEmpty else { return }
        let noteMatch = (displayedNotes + allCoursesNotes + builtInNotes).first(where: { $0.filePath == sourcePath })
        let rawContent = noteMatch?.content ?? (try? String(contentsOfFile: sourcePath, encoding: .utf8)) ?? ""
        guard !rawContent.isEmpty else { return }
        let updated = ObsidianVaultService.wrapUnlinkedMention(in: rawContent, noteTitle: targetTitle, lineNumber: lineNumber)
        guard updated != rawContent else { return }
        do {
            let stem = URL(fileURLWithPath: sourcePath).deletingPathExtension().lastPathComponent
            let shouldWriteDisk = persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
            _ = try ObsidianVaultService.saveBuiltInNote(
                title: stem,
                content: updated,
                existingFilePath: sourcePath,
                course: currentCourse,
                vaultPath: obsidianVaultPath,
                writeToDisk: shouldWriteDisk
            )
            refreshObsidianGraph()
            toast("已将《\(stem)》第 \(lineNumber) 行提及转为 [[\(targetTitle)]] 双向链接")
        } catch {
            toast("建立双链失败：\(error.localizedDescription)")
        }
    }

    func openBuiltInNoteWorkbench(preferCategory: BuiltInNoteCategory? = nil, matchingTitle: String? = nil) {
        if !enabledModules.contains(.notes) {
            toggleModule(.notes)
        }
        activeModule = .notes
        isEditingBuiltInNote = false
        let shouldWriteDisk = persistenceEnabled || FileManager.default.fileExists(atPath: obsidianVaultPath)
        if shouldWriteDisk {
            _ = syncToObsidianVault(silent: true)
        } else {
            refreshObsidianGraph()
        }
        if let query = matchingTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            let lower = query.lowercased()
            if let hit = displayedNotes.first(where: { $0.title.lowercased() == lower })
                ?? displayedNotes.first(where: { $0.title.lowercased().contains(lower) || lower.contains($0.title.lowercased()) }) {
                selectBuiltInNote(hit.id)
                return
            }
        }
        if let preferCategory, let hit = builtInNotes.first(where: { $0.category == preferCategory }) {
            selectBuiltInNote(hit.id)
        } else if let first = displayedNotes.first ?? builtInNotes.first {
            selectBuiltInNote(first.id)
        }
    }

    func openOrCreateNoteByWikiLink(_ rawTarget: String) {
        let cleanTitle = rawTarget
            .components(separatedBy: "|").first ?? rawTarget
        let target = cleanTitle
            .components(separatedBy: "#").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !target.isEmpty else { return }

        if !enabledModules.contains(.notes) {
            toggleModule(.notes)
        }
        activeModule = .notes
        refreshGlobalVaultData()
        let lower = target.lowercased()
        if let exact = builtInNotes.first(where: { $0.title.lowercased() == lower })
            ?? builtInNotes.first(where: { $0.title.lowercased().contains(lower) || lower.contains($0.title.lowercased()) }) {
            selectBuiltInNote(exact.id)
            return
        }
        if let globalHit = allCoursesNotes.first(where: { $0.title.lowercased() == lower })
            ?? allCoursesNotes.first(where: { $0.title.lowercased().contains(lower) || lower.contains($0.title.lowercased()) }) {
            noteScopeAllCourses = true
            selectBuiltInNote(globalHit.id)
            return
        }
        let matchingKnowledge = ObsidianVaultService.findKnowledgeNode(matching: target, in: currentCourse.knowledgeRoot)
        _ = createNewBuiltInNote(title: target, linkedNode: matchingKnowledge, blankTemplate: matchingKnowledge == nil)
    }

    func openNodeInBuiltInNotes(graphNode: ObsidianGraphNode?, knowledgeNode: KnowledgeNode?, switchToNotesTab: Bool = true) {
        let targetTitle = (graphNode?.title ?? knowledgeNode?.title ?? "")
            .replacingOccurrences(of: "📄 ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if switchToNotesTab {
            if !enabledModules.contains(.notes) {
                toggleModule(.notes)
            }
            activeModule = .notes
        }
        if let filePath = graphNode?.filePath,
           let byPath = (builtInNotes + allCoursesNotes).first(where: { $0.filePath == filePath }) {
            if !builtInNotes.contains(where: { $0.id == byPath.id }) {
                noteScopeAllCourses = true
            }
            selectBuiltInNote(byPath.id)
            return
        }
        if !targetTitle.isEmpty {
            let lower = targetTitle.lowercased()
            if let byTitle = (builtInNotes + allCoursesNotes).first(where: { $0.title.lowercased() == lower })
                ?? (builtInNotes + allCoursesNotes).first(where: { $0.title.lowercased().contains(lower) || lower.contains($0.title.lowercased()) }) {
                if !builtInNotes.contains(where: { $0.id == byTitle.id }) {
                    noteScopeAllCourses = true
                }
                selectBuiltInNote(byTitle.id)
                return
            }
        }
        _ = createNewBuiltInNote(title: targetTitle.isEmpty ? nil : targetTitle, linkedNode: knowledgeNode)
    }

    func insertWikiLinkIntoDraft(_ targetTitle: String) {
        let clean = targetTitle.replacingOccurrences(of: "📄 ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isEditingBuiltInNote = true
        let token = "[[\(clean)]]"
        if builtInNoteDraftContent.isEmpty {
            builtInNoteDraftContent = token
        } else if builtInNoteDraftContent.hasSuffix("\n") || builtInNoteDraftContent.hasSuffix(" ") {
            builtInNoteDraftContent += token
        } else {
            builtInNoteDraftContent += "\n- 关联双链：\(token)"
        }
    }

    func appendCurrentBoardToDraft() {
        isEditingBuiltInNote = true
        let boardText = currentBoard.isEmpty ? "（当前板书为空）" : currentBoard.joined(separator: "\n")
        builtInNoteDraftContent += "\n\n### 课堂同步板书摘录\n```text\n\(boardText)\n```\n"
    }

    func appendLatestDialogueToDraft() {
        isEditingBuiltInNote = true
        let recent = sessionMessages.suffix(4)
        let lines = recent.isEmpty
            ? "- 尚未开展语音对话"
            : recent.map { "- **\($0.role == "tutor" ? "同桌老师" : "我")**：\($0.content)" }.joined(separator: "\n")
        builtInNoteDraftContent += "\n\n### 课堂语音问答摘录\n\(lines)\n"
    }

    func chooseObsidianVaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "设为内置笔记存储目录"
        panel.message = "选择内置 Markdown 笔记库的本地存储文件夹（默认放在应用独立数据目录）"
        if !obsidianVaultPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: obsidianVaultPath)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        obsidianVaultPath = url.path
        persistState()
        refreshObsidianGraph()
        toast("已切换内置笔记存储目录：\(url.lastPathComponent)")
    }

    @discardableResult
    func syncToObsidianVault(silent: Bool = false) -> ObsidianSyncResult? {
        do {
            let result = try ObsidianVaultService.syncCourseToVault(
                course: currentCourse,
                materials: courseMaterials,
                dialogue: sessionMessages,
                boardLines: currentBoard,
                summary: lastSessionSummary,
                ownership: currentCourse.ownership,
                vaultPath: obsidianVaultPath
            )
            lastObsidianSyncResult = result
            refreshObsidianGraph()
            persistState()
            if !silent {
                let fileCount = result.writtenFiles.count
                toast("已同步 \(fileCount) 篇 .md 笔记并更新双链关系图谱")
                speak("已把今天《\(currentCourse.name)》的学习总览、错题队列和课堂对话写入内置 Markdown 笔记库，并更新了双向链接关系图谱。") { [weak self] in
                    self?.status = .idle
                }
            }
            return result
        } catch {
            if !silent {
                toast("同步 Markdown 笔记失败：\(error.localizedDescription)")
            }
            return nil
        }
    }

    func appendNodeToObsidianDailyNote(_ node: KnowledgeNode) {
        selectedNodeID = node.id
        recordDialogue(role: "tutor", content: "📝 沉淀节点摘要：[[\(node.title)]]（\(node.mastery.rawValue)）—— \(node.summary)")
        _ = syncToObsidianVault(silent: false)
        if let daily = builtInNotes.first(where: { $0.category == .dailyReview }) {
            selectBuiltInNote(daily.id)
        }
    }

    func exportCoursePack() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(currentCourse.name).tutorcourse.json"
        panel.message = "导出通用课程包 v1 (.tutorcourse.json)，含资料章节、判分标准、模块配置与知识导图"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let data = try? TutorCoursePackCodec.encodeV1(
            course: currentCourse,
            materials: courseMaterials,
            enabledModules: enabledModules,
            voiceSettings: voiceSettings
        ) {
            try? data.write(to: url, options: .atomic)
            toast("已导出课程包 v1：\(url.lastPathComponent)")
        }
    }

    func importCoursePack() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择 .tutorcourse.json 课程包文件导入平台（兼容 v0/v1）"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let decoded = try? TutorCoursePackCodec.decodeAndMigrate(data: data) else {
            toast("课程包格式解析失败，请选择有效的 .tutorcourse.json 文件")
            return
        }
        var imported = decoded.pack.course
        imported.id = "imported-\(UUID().uuidString.prefix(6))"
        courses.append(imported)
        let preservedModules = decoded.pack.modulePolicy.enabledModules.isEmpty
            ? imported.category.defaultModules
            : decoded.pack.modulePolicy.enabledModules
        enabledModulesByCourse[imported.id] = preservedModules
        if !decoded.pack.materials.isEmpty {
            materialsByCourse[imported.id] = decoded.pack.materials
            if persistenceEnabled {
                MaterialStore.save(materialsByCourse)
            }
        }
        currentCourseIndex = courses.count - 1
        syncCourseInitialView()
        activeModule = preservedModules.first ?? .current
        showingCourseSetup = !isCourseReady
        persistState()
        toast(decoded.migratedFromV0
            ? "已导入并升级 v0 课程包：《\(imported.name)》"
            : "成功导入课程包 v1：《\(imported.name)》")
    }

    func toggleLessonProviderMode() {
        var next = voiceSettings
        next.lessonProviderMode = (voiceSettings.lessonProviderMode == .scriptedOffline) ? .remoteAgent : .scriptedOffline
        saveVoiceSettings(next)
        if next.lessonProviderMode == .scriptedOffline {
            toast("教学大脑已切换为：\(next.lessonProviderMode.displayName)")
            return
        }
        RemoteAgentDiagnostics.probeConnection(settings: next, activeVerifyGateway: false) { [weak self] result in
            guard let self else { return }
            self.isRemoteAgentReachable = result.connected
            self.remoteAgentStatusText = result.message
            if result.connected {
                self.toast("教学大脑已连接：\(result.message)")
            } else {
                self.showingVoiceSettings = true
                self.toast("远程 Agent 未连通：\(result.message)")
            }
        }
    }

    func setLessonProviderMode(_ mode: LessonProviderMode) {
        var next = voiceSettings
        next.lessonProviderMode = mode
        saveVoiceSettings(next)
        if mode == .scriptedOffline {
            toast("已切换为本地脚本引擎")
        }
    }

    func refreshRemoteAgentStatus(activeVerify: Bool = false) {
        guard voiceSettings.lessonProviderMode == .remoteAgent else {
            isRemoteAgentReachable = false
            remoteAgentStatusText = "当前为本地脚本模式"
            return
        }
        RemoteAgentDiagnostics.probeConnection(settings: voiceSettings, activeVerifyGateway: activeVerify) { [weak self] result in
            guard let self else { return }
            self.isRemoteAgentReachable = result.connected
            self.remoteAgentStatusText = result.message
        }
    }

    func shareScreen() {
        var parts: [String] = [
            "课程：《\(currentCourse.name)》（\(currentCourse.category.rawValue)）",
            "当前右侧教具模块：\(activeModule.displayTitle)（\(activeModule.rawValue)）"
        ]
        if let node = findNode(id: selectedNodeID, in: currentCourse.knowledgeRoot) {
            parts.append("选中知识节点：《\(node.title)》（\(node.mastery.rawValue)）— \(node.summary.prefix(120))")
        }
        if !customQuestionPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("当前专项题目：\(customQuestionPrompt.prefix(140))")
        } else {
            parts.append("当前课堂环节：\(current.phase)")
        }
        let visibleLines = revealedBoardLines.suffix(4)
        if !visibleLines.isEmpty {
            parts.append("当前可见板书：\n" + visibleLines.joined(separator: "\n"))
        }
        sharedWorkbenchContext = parts.joined(separator: "\n")
        stateText = "屏幕共见 · 已把当前板书与「\(activeModule.displayTitle)」画面递给老师，直接开口问"
        caption = "已把当前《\(currentCourse.name)》· \(activeModule.displayTitle) 教具与板书画面递给老师，直接开口问你想弄懂的地方。"
        toast("已把当前板书与教具画面递给老师，直接开口问")
        if persistenceEnabled && started && !voiceBusy && status != .listening {
            enterListeningState()
        }
    }

    func settings() {
        showingVoiceSettings = true
    }

    func saveVoiceSettings(_ settings: VoiceSettings) {
        let sanitized = settings.sanitized()
        voiceSettings = sanitized
        if persistenceEnabled {
            VoiceSettingsStore.save(sanitized)
        }
        breezeVoice.updateLivePlayback(settings: sanitized)
        if persistenceEnabled && sanitized.lessonProviderMode == .remoteAgent {
            refreshRemoteAgentStatus(activeVerify: false)
        } else if sanitized.lessonProviderMode == .scriptedOffline {
            isRemoteAgentReachable = false
            remoteAgentStatusText = "当前为本地脚本模式"
        }
        toast("语音与引擎设置已保存")
    }

    func applyTonePreset(name: String, rate: Double, pitch: Double, intonation: Double, colloquial: Bool) {
        var s = voiceSettings
        s.tonePresetName = name
        s.speechRate = rate
        s.pitchSemitones = pitch
        s.intonation = intonation
        s.colloquialRewrite = colloquial
        s.temperature = String(format: "%.2f", intonation)
        saveVoiceSettings(s)
        toast("已切换语气风格：\(name) (\(String(format: "%.2gx", voiceSettings.speechRate)))")
    }

    func adjustSpeechRate(delta: Double) {
        var s = voiceSettings
        s.speechRate = (max(0.65, min(1.60, s.speechRate + delta)) * 20).rounded() / 20
        saveVoiceSettings(s)
        toast("当前语速：\(String(format: "%.2fx", voiceSettings.speechRate))")
    }

    func testVoice(_ settings: VoiceSettings) {
        saveVoiceSettings(settings)
        stopSpeaking()
        let sample = "先不急着往前走。今天我们用一对一问答的方式，把这节课的核心主线和知识导图彻底走通。"
        speak(sample) { [weak self] in
            self?.status = .idle
            self?.stateText = "试听结束"
        }
    }

    func toast(_ message: String) {
        toastWork?.cancel()
        toast = message
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                if self?.toast == message {
                    self?.toast = ""
                }
            }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }
}

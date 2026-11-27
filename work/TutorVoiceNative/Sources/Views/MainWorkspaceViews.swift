import SwiftUI
import AppKit

// MARK: - Codex Design System & Theme

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

enum CodexTheme {
    static let canvasBg = Color(hex: 0xEEF1F6)
    static let stageBgTop = Color(hex: 0xF8FAFC)
    static let stageBgBottom = Color(hex: 0xE2E8F0)
    static let surface = Color.white
    static let surfaceSecondary = Color(hex: 0xE8ECF2)
    static let controlBg = Color(hex: 0xEEF2F6)
    static let controlBorder = Color(hex: 0x94A3B8)
    static let inputBg = Color(hex: 0xF8FAFC)
    static let inputBorder = Color(hex: 0x64748B)
    static let border = Color(hex: 0xCBD5E1)
    static let borderSubtle = Color(hex: 0xCBD5E1)

    static let textPrimary = Color(hex: 0x0F172A)
    static let textSecondary = Color(hex: 0x475569)
    static let textTertiary = Color(hex: 0x64748B)

    static let accent = Color(hex: 0x0D9488)
    static let accentSoft = Color(hex: 0xCCFBF1)

    static let blue = Color(hex: 0x2563EB)
    static let blueSoft = Color(hex: 0xDBEAFE)

    static let violet = Color(hex: 0x7C3AED)
    static let violetSoft = Color(hex: 0xEDE9FE)

    static let amber = Color(hex: 0xD97706)
    static let amberSoft = Color(hex: 0xFEF3C7)

    static let red = Color(hex: 0xDC2626)
    static let redSoft = Color(hex: 0xFEE2E2)
}

extension View {
    /// High-contrast input well so TextField / SecureField never blends into white cards or Dark Mode.
    func codexInputBox() -> some View {
        self
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(CodexTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.inputBorder, lineWidth: 1.3))
    }

    /// High-contrast multi-line TextEditor container.
    func codexEditorBox(height: CGFloat) -> some View {
        self
            .font(.system(size: 12.5))
            .foregroundStyle(CodexTheme.textPrimary)
            .scrollContentBackground(.hidden)
            .frame(height: height)
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.inputBorder, lineWidth: 1.3))
    }
}

// MARK: - Main Window ContentView

public struct ContentView: View {
    @StateObject private var teacher = Teacher()
    @State private var keyboardMonitor: Any? = nil

    public init() {}

    private var hasActiveModalSheet: Bool {
        teacher.showingVoiceSettings
            || teacher.showingNewCourseSheet
            || teacher.showingModulePicker
            || teacher.showingCourseSetup
            || teacher.showingAIOnboarding
    }

    public var body: some View {
        HStack(spacing: 0) {
            StageView(teacher: teacher)
                .frame(minWidth: 390, idealWidth: 420, maxWidth: 440)
            Rectangle()
                .fill(CodexTheme.controlBorder.opacity(0.65))
                .frame(width: 1)
            MaterialView(teacher: teacher)
                .frame(minWidth: 640, maxWidth: .infinity)
        }
        .frame(minWidth: 1040, minHeight: 680)
        .foregroundStyle(CodexTheme.textPrimary)
        .background(CodexTheme.canvasBg)
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .onAppear {
            guard keyboardMonitor == nil else { return }
            keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
                guard !hasActiveModalSheet else { return event }
                guard NSApp.keyWindow?.sheets.isEmpty ?? true else { return event }
                if NSApp.keyWindow?.firstResponder is NSText {
                    return event
                }
                let blockedMods = event.modifierFlags.intersection([.command, .option, .control])
                guard blockedMods.isEmpty else { return event }
                if event.keyCode == 49 { // Space: tap to barge in / hold to speak
                    if event.type == .keyDown {
                        if !event.isARepeat {
                            Task { @MainActor in
                                teacher.handleSpaceKeyDown()
                            }
                        }
                        return nil
                    } else if event.type == .keyUp {
                        Task { @MainActor in
                            teacher.handleSpaceKeyUp()
                        }
                        return nil
                    }
                } else if event.keyCode == 53 && event.type == .keyDown { // Esc: pause speech or hold thought
                    if teacher.status == .speaking || teacher.voiceBusy || (teacher.speechInput.isRecording && teacher.voiceReplyMode == .autoHandsFree && !teacher.isHoldingThought) {
                        Task { @MainActor in
                            teacher.handleEscapeShortcut()
                        }
                        return nil
                    }
                }
                return event
            }
        }
        .onDisappear {
            if let monitor = keyboardMonitor {
                NSEvent.removeMonitor(monitor)
                keyboardMonitor = nil
            }
        }
        .sheet(isPresented: $teacher.showingVoiceSettings) {
            VoiceSettingsView(teacher: teacher)
                .preferredColorScheme(.light)
                .environment(\.colorScheme, .light)
        }
        .sheet(isPresented: $teacher.showingNewCourseSheet) {
            NewCourseSheet(teacher: teacher)
                .preferredColorScheme(.light)
                .environment(\.colorScheme, .light)
        }
        .sheet(isPresented: $teacher.showingModulePicker) {
            ModuleManagerSheet(teacher: teacher)
                .preferredColorScheme(.light)
                .environment(\.colorScheme, .light)
        }
        .sheet(isPresented: $teacher.showingCourseSetup) {
            CourseMaterialSetupSheet(teacher: teacher)
                .preferredColorScheme(.light)
                .environment(\.colorScheme, .light)
        }
        .sheet(isPresented: $teacher.showingAIOnboarding) {
            AIOnboardingSheet(teacher: teacher)
                .preferredColorScheme(.light)
                .environment(\.colorScheme, .light)
        }
        .onChange(of: teacher.showingCourseSetup) { isShowing in
            if !isShowing {
                teacher.presentAIOnboardingIfNeeded()
            }
        }
        .overlay(alignment: .bottom) {
            if !teacher.toast.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13))
                        .foregroundStyle(CodexTheme.accent)
                    Text(teacher.toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(Color(hex: 0x18181B).opacity(0.94))
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                )
                .padding(.bottom, 28)
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Left Tutor StageView

struct StageView: View {
    @ObservedObject var teacher: Teacher

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [CodexTheme.stageBgTop, CodexTheme.stageBgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top header bar with safe space for macOS traffic lights
                HStack(spacing: 10) {
                    Spacer().frame(width: 70)

                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color(hex: 0x18181B))
                                .frame(width: 26, height: 26)
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        Text("同桌老师")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                            .lineLimit(1)
                            .fixedSize()

                        HStack(spacing: 5) {
                            Circle()
                                .fill(CodexTheme.accent)
                                .frame(width: 6, height: 6)
                            Text(
                                teacher.voiceSettings.providerTrack == "cloud_realtime_pro"
                                    ? "云端语音"
                                    : (teacher.voiceSettings.providerTrack == "system_instant" ? "极速语音" : "自然音色")
                            )
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .fixedSize()
                        .background(Capsule().fill(CodexTheme.accentSoft))
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        let isSharingScreen = !teacher.sharedWorkbenchContext.isEmpty
                        Button(action: { teacher.shareScreen() }) {
                            HStack(spacing: 5) {
                                Image(systemName: isSharingScreen ? "eye.fill" : "eye")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(isSharingScreen ? "已共见" : "递给老师看")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSharingScreen ? CodexTheme.accent : CodexTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .fixedSize()
                            .background(RoundedRectangle(cornerRadius: 7).fill(isSharingScreen ? CodexTheme.accentSoft : Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(isSharingScreen ? CodexTheme.accent.opacity(0.55) : CodexTheme.controlBorder, lineWidth: 1.25))
                            .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
                        }
                        .buttonStyle(.plain)
                        .help("把当前右侧板书、导图节点或教具画面实时递给老师提问（屏幕共见）")

                        Button(action: { teacher.settings() }) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                                .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                        }
                        .buttonStyle(.plain)
                        .help("声音与 AI 老师设置")
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 52)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 10)

                        // Center glowing Orb (tap to barge in while teacher is speaking)
                        OrbView(status: teacher.status, pulse: teacher.pulse)
                            .scaleEffect(0.86)
                            .frame(width: 196, height: 196)
                            .contentShape(Circle())
                            .onTapGesture {
                                if teacher.status == .speaking || teacher.voiceBusy {
                                    teacher.bargeInAndListen()
                                }
                            }
                            .help((teacher.status == .speaking || teacher.voiceBusy) ? "点击光球或按 Space 随时打断老师" : "同桌老师语音舞台")

                        // Status capsule pill (with live thinking spinner when waiting on LLM/Agent)
                        HStack(spacing: 8) {
                            if teacher.isThinking {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Circle()
                                    .fill(statusColor)
                                    .frame(width: 7, height: 7)
                                    .shadow(color: statusColor.opacity(0.7), radius: 5)
                            }

                            Text(teacher.stateText)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(teacher.isThinking ? CodexTheme.violet : CodexTheme.textPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(teacher.isThinking ? CodexTheme.violetSoft : Color.white.opacity(0.94))
                                .shadow(color: Color.black.opacity(0.04), radius: 8, y: 2)
                        )
                        .overlay(
                            Capsule()
                                .stroke(teacher.isThinking ? CodexTheme.violet.opacity(0.45) : CodexTheme.border, lineWidth: 1)
                        )
                        .padding(.top, 10)

                        if (teacher.status == .speaking || teacher.voiceBusy) && teacher.speechInput.isBargeInMonitoring {
                            HStack(spacing: 5) {
                                Image(systemName: "ear.and.waveform")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(teacher.speechInput.echoIsolationStatus.studentFriendlyLabel)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(CodexTheme.accent)
                            .padding(.horizontal, 14)
                            .padding(.top, 5)
                        }

                        if !teacher.sharedWorkbenchContext.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "eye.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("屏幕共见中 · 老师正看着「\(teacher.activeModule.displayTitle)」")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(CodexTheme.blue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(CodexTheme.blueSoft))
                            .padding(.top, 6)
                        }

                        // Utterance / Caption
                        Text(teacher.caption)
                            .font(.system(size: 13))
                            .lineSpacing(5)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(CodexTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 380, alignment: .center)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)

                        // Localized clickable recurring error gene pills
                        if !teacher.topCourseErrorGenes.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(teacher.topCourseErrorGenes.prefix(2), id: \.key) { gene in
                                    Button(action: { teacher.practiceErrorGene(gene.key) }) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "exclamationmark.circle.fill")
                                                .font(.system(size: 10))
                                            Text("高频卡点：\(teacher.localizedErrorGeneTitle(gene.key)) (\(gene.count)次 · 点我专项练)")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .lineLimit(1)
                                        }
                                        .foregroundStyle(CodexTheme.amber)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(CodexTheme.amberSoft))
                                        .overlay(Capsule().stroke(CodexTheme.amber.opacity(0.35), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help("点击立刻针对「\(teacher.localizedErrorGeneTitle(gene.key))」做一次反例验证训练")
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 7)
                        }

                        // Live student voice transcript pill on the main stage
                        let trimmedAnswer = teacher.answerText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if teacher.speechInput.isRecording || !trimmedAnswer.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: teacher.speechInput.isRecording ? "waveform" : "quote.bubble.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.accent)
                                Text(trimmedAnswer.isEmpty ? "正在聆听你的声音…" : "你正在说：「\(trimmedAnswer)」")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .lineLimit(2)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(teacher.speechInput.isRecording ? CodexTheme.amberSoft : CodexTheme.accentSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke((teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.accent).opacity(0.35), lineWidth: 1)
                            )
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                        }

                        Spacer(minLength: 10)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                // 1-Tap natural classroom actions right above the tutor dock
                if teacher.started || teacher.awaiting || !teacher.customQuestionPrompt.isEmpty {
                    QuickClassroomActionsStrip(teacher: teacher)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 10)
                }

                // Modern Floating Dock
                HStack(spacing: 11) {
                    Button(action: { teacher.prevStep() }) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle((!teacher.started || teacher.stepIndex <= 0) ? CodexTheme.textTertiary : CodexTheme.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(CodexTheme.controlBg))
                            .overlay(Circle().stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                    }
                    .buttonStyle(.plain)
                    .disabled(!teacher.started || teacher.stepIndex <= 0)
                    .help("回到上一步")

                    DockButton(system: "point.3.connected.trianglepath.dotted", label: "查看知识导图") {
                        if !teacher.enabledModules.contains(.knowledgeMap) {
                            teacher.toggleModule(.knowledgeMap)
                        }
                        teacher.activeModule = .knowledgeMap
                    }

                    Button(action: { teacher.mainButton() }) {
                        ZStack {
                            Circle()
                                .fill(Color(hex: 0x0F172A))
                                .frame(width: 52, height: 52)
                                .shadow(color: Color.black.opacity(0.24), radius: 10, y: 3)

                            Image(systemName: teacher.started ? (teacher.awaiting ? "arrow.clockwise" : "chevron.right") : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: teacher.started && !teacher.awaiting ? 1 : (teacher.started ? 0 : 2))
                        }
                    }
                    .buttonStyle(.plain)
                    .help(teacher.started ? (teacher.awaiting ? "重听问题 / 继续" : "下一步") : "开始一对一上课")

                    let isTeacherSpeaking = teacher.status == .speaking || teacher.voiceBusy
                    Button(action: { teacher.toggleSpeechRecording() }) {
                        Image(systemName: isTeacherSpeaking ? "hand.raised.fill" : (teacher.speechInput.isRecording ? "waveform.circle.fill" : "mic.fill"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isTeacherSpeaking ? .white : (teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.textPrimary))
                            .frame(width: 44, height: 44)
                            .background(
                                Circle()
                                    .fill(isTeacherSpeaking ? CodexTheme.red : (teacher.speechInput.isRecording ? CodexTheme.amberSoft : CodexTheme.controlBg))
                            )
                            .overlay(
                                Circle()
                                    .stroke(isTeacherSpeaking ? CodexTheme.red : (teacher.speechInput.isRecording ? CodexTheme.amber : CodexTheme.controlBorder), lineWidth: 1.25)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(isTeacherSpeaking ? "点击打断老师并立即开口 (Space)" : (teacher.voiceReplyMode == .pushToTalk ? "点击开始/结束语音回答 (Space)" : "开启麦克风直接对老师说话 (Space)"))

                    DockButton(system: "xmark", danger: true, label: "下课并生成诊断") {
                        teacher.finishLesson()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(0.10), radius: 16, y: 4)
                )
                .overlay(Capsule().stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                .padding(.bottom, 20)
            }
        }
    }

    private var statusColor: Color {
        if teacher.isThinking { return CodexTheme.violet }
        switch teacher.status {
        case .speaking: return Color(hex: 0x38BDF8)
        case .listening: return Color(hex: 0xF59E0B)
        case .idle: return Color(hex: 0x6366F1)
        }
    }
}

private struct TurnFeedbackAppearance {
    let fg: Color
    let bg: Color
    let icon: String

    static func style(for kind: TurnFeedbackKind) -> TurnFeedbackAppearance {
        switch kind {
        case .correct:
            return TurnFeedbackAppearance(fg: CodexTheme.accent, bg: CodexTheme.accentSoft, icon: "checkmark.seal.fill")
        case .hint:
            return TurnFeedbackAppearance(fg: CodexTheme.amber, bg: CodexTheme.amberSoft, icon: "lightbulb.fill")
        case .scaffold:
            return TurnFeedbackAppearance(fg: Color(hex: 0xEA580C), bg: CodexTheme.amberSoft, icon: "stairs")
        case .bridge:
            return TurnFeedbackAppearance(fg: CodexTheme.violet, bg: CodexTheme.violetSoft, icon: "arrow.uturn.right.circle.fill")
        case .meta:
            return TurnFeedbackAppearance(fg: CodexTheme.blue, bg: CodexTheme.blueSoft, icon: "bubble.left.and.bubble.right.fill")
        }
    }
}

struct TurnFeedbackStagePill: View {
    let feedback: TurnFeedback

    var body: some View {
        let style = TurnFeedbackAppearance.style(for: feedback.kind)
        HStack(spacing: 6) {
            Image(systemName: style.icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(style.fg)
            Text("\(feedback.title) · \(feedback.detail)")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(style.fg)
                .lineLimit(1)

            if feedback.rung > 0 {
                HStack(spacing: 3) {
                    ForEach(1...3, id: \.self) { idx in
                        Circle()
                            .fill(idx <= feedback.rung ? style.fg : style.fg.opacity(0.22))
                            .frame(width: 5, height: 5)
                    }
                }
                .padding(.leading, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(style.bg))
        .overlay(Capsule().stroke(style.fg.opacity(0.32), lineWidth: 1))
    }
}

struct TurnFeedbackBannerView: View {
    let feedback: TurnFeedback

    var body: some View {
        let style = TurnFeedbackAppearance.style(for: feedback.kind)
        HStack(spacing: 10) {
            Image(systemName: style.icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(style.fg)
            VStack(alignment: .leading, spacing: 2) {
                Text(feedback.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(style.fg)
                Text(feedback.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(CodexTheme.textPrimary)
            }
            Spacer()
            if feedback.rung > 0 {
                HStack(spacing: 4) {
                    Text("提示阶梯 \(feedback.rung)/3")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(style.fg)
                    ForEach(1...3, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= feedback.rung ? style.fg : style.fg.opacity(0.22))
                            .frame(width: 14, height: 5)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 9).fill(style.bg))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(style.fg.opacity(0.30), lineWidth: 1))
    }
}

struct QuickClassroomActionsStrip: View {
    @ObservedObject var teacher: Teacher

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(QuickClassroomAction.allCases) { action in
                    SocraticActionChip(icon: action.icon, title: action.title) {
                        teacher.performQuickClassroomAction(action)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

struct SocraticActionChip: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CodexTheme.accent)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(CodexTheme.controlBg))
            .overlay(Capsule().stroke(CodexTheme.controlBorder, lineWidth: 1.2))
            .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }
}

struct OrbView: View {
    let status: OrbStatus
    let pulse: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: ambientColors,
                        center: .center,
                        startRadius: 28,
                        endRadius: 120
                    )
                )
                .frame(width: 230, height: 230)
                .scaleEffect(1 + pulse * 0.13)
                .blur(radius: 24)
                .opacity(status == .idle ? 0.60 : 0.88)

            if status == .speaking || status == .listening {
                Circle()
                    .stroke((status == .speaking ? Color(hex: 0x38BDF8) : Color(hex: 0xF59E0B)).opacity(0.40 - Double(pulse) * 0.18), lineWidth: 1.5)
                    .frame(width: 192, height: 192)
                    .scaleEffect(1 + pulse * 0.24)
                Circle()
                    .stroke((status == .speaking ? Color(hex: 0x818CF8) : Color(hex: 0xFBBF24)).opacity(0.30 - Double(pulse) * 0.14), lineWidth: 1)
                    .frame(width: 210, height: 210)
                    .scaleEffect(1 + pulse * 0.35)
            }

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: coreColors,
                            center: UnitPoint(x: 0.35, y: 0.30),
                            startRadius: 6,
                            endRadius: 96
                        )
                    )

                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.48))
                        .blur(radius: 16)
                        .offset(x: -28, y: -32)
                        .frame(width: 88, height: 74)

                    Circle()
                        .fill(secondaryGlowColor.opacity(0.55))
                        .blur(radius: 18)
                        .offset(x: 32, y: -24)
                        .frame(width: 88, height: 74)

                    Circle()
                        .fill(accentGlowColor.opacity(0.60))
                        .blur(radius: 20)
                        .offset(x: 22, y: 38)
                        .frame(width: 105, height: 88)
                }
                .clipShape(Circle())

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                    )
                    .padding(2)

                Circle()
                    .stroke(Color.white.opacity(0.60), lineWidth: 1)
            }
            .frame(width: 174, height: 174)
            .shadow(color: shadowColor.opacity(status == .idle ? 0.28 : 0.45), radius: 26, x: 0, y: 12)
            .scaleEffect(1 + (status != .idle ? pulse * 0.06 : 0))
            .animation(.easeOut(duration: 0.12), value: pulse)
        }
    }

    private var ambientColors: [Color] {
        switch status {
        case .speaking:
            return [Color(hex: 0x38BDF8).opacity(0.6), Color(hex: 0x6366F1).opacity(0.25), .clear]
        case .listening:
            return [Color(hex: 0xF59E0B).opacity(0.6), Color(hex: 0xEF4444).opacity(0.20), .clear]
        case .idle:
            return [Color(hex: 0x818CF8).opacity(0.45), Color(hex: 0x38BDF8).opacity(0.20), .clear]
        }
    }

    private var coreColors: [Color] {
        switch status {
        case .speaking:
            return [Color(hex: 0xE0F2FE), Color(hex: 0x38BDF8), Color(hex: 0x2563EB), Color(hex: 0x7C3AED), Color(hex: 0x0F172A)]
        case .listening:
            return [Color(hex: 0xFEF3C7), Color(hex: 0xFDE68A), Color(hex: 0xF59E0B), Color(hex: 0xEA580C), Color(hex: 0x451A03)]
        case .idle:
            return [Color(hex: 0xEEF2FF), Color(hex: 0xC7D2FE), Color(hex: 0x818CF8), Color(hex: 0x4F46E5), Color(hex: 0x1E1B4B)]
        }
    }

    private var secondaryGlowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x818CF8)
        case .listening: return Color(hex: 0xFBBF24)
        case .idle: return Color(hex: 0x38BDF8)
        }
    }

    private var accentGlowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x06B6D4)
        case .listening: return Color(hex: 0xF97316)
        case .idle: return Color(hex: 0xC084FC)
        }
    }

    private var shadowColor: Color {
        switch status {
        case .speaking: return Color(hex: 0x2563EB)
        case .listening: return Color(hex: 0xD97706)
        case .idle: return Color(hex: 0x4F46E5)
        }
    }
}

struct DockButton: View {
    let system: String
    var danger: Bool = false
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(danger ? CodexTheme.red : CodexTheme.textPrimary)
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(danger ? CodexTheme.redSoft : CodexTheme.controlBg)
                )
                .overlay(
                    Circle()
                        .stroke(danger ? CodexTheme.red.opacity(0.55) : CodexTheme.controlBorder, lineWidth: 1.25)
                )
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

// MARK: - Right Pluggable Workspace (MaterialView)

struct MaterialView: View {
    @ObservedObject var teacher: Teacher
    @State private var isBoardCollapsed: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Top Header: Subject Switcher + Progress + Module Bar
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            // Subject Selector Menu
                            Menu {
                                Section("内置六大学科示范课") {
                                    ForEach(teacher.builtInCourseEntries, id: \.course.id) { entry in
                                        Button(action: { teacher.selectCourse(at: entry.index) }) {
                                            HStack {
                                                Image(systemName: entry.course.category.icon)
                                                Text(entry.course.name)
                                                if entry.index == teacher.currentCourseIndex {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                                if !teacher.customCourseEntries.isEmpty {
                                    Section("我的自定义课程") {
                                        ForEach(teacher.customCourseEntries, id: \.course.id) { entry in
                                            Button(action: { teacher.selectCourse(at: entry.index) }) {
                                                HStack {
                                                    Image(systemName: entry.course.category.icon)
                                                    Text(entry.course.name)
                                                    if entry.index == teacher.currentCourseIndex {
                                                        Image(systemName: "checkmark")
                                                    }
                                                }
                                            }
                                        }
                                        Menu("删除自定义课程…") {
                                            ForEach(teacher.customCourseEntries, id: \.course.id) { entry in
                                                Button(role: .destructive, action: {
                                                    teacher.deleteCustomCourse(id: entry.course.id)
                                                }) {
                                                    Label("删除「\(entry.course.name)」", systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                }
                                Divider()
                                Button(action: { teacher.showingNewCourseSheet = true }) {
                                    Label("＋ 新建任意学科课程 (语数英物化生政史地/音乐/美术/法律)…", systemImage: "plus.circle.fill")
                                }
                                Button(action: { teacher.importCoursePack() }) {
                                    Label("📥 导入课程包 (.tutorcourse.json)…", systemImage: "square.and.arrow.down.on.square")
                                }
                                Button(action: { teacher.exportCoursePack() }) {
                                    Label("📤 导出当前课程包 (.tutorcourse.json)…", systemImage: "square.and.arrow.up.on.square")
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: teacher.currentCourse.category.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CodexTheme.accent)
                                    Text(teacher.currentCourse.category.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(CodexTheme.controlBg))
                                .overlay(Capsule().stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            Text("·")
                                .foregroundStyle(CodexTheme.textTertiary)

                            Text(teacher.current.phase)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Button(action: { teacher.showingNewCourseSheet = true }) {
                                HStack(spacing: 3) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .bold))
                                    Text("新建学科")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .foregroundStyle(CodexTheme.blue)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .fixedSize()
                                .background(Capsule().fill(CodexTheme.blueSoft))
                                .overlay(Capsule().stroke(CodexTheme.blue.opacity(0.45), lineWidth: 1.15))
                            }
                            .buttonStyle(.plain)
                        }

                        Text(teacher.currentCourse.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .layoutPriority(0)

                    Spacer(minLength: 8)

                    HStack(spacing: 12) {
                        let activePreset = teacher.voiceSettings.activeLLMProviderPreset
                        let trimmedModel = teacher.voiceSettings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
                        let activeModelID = trimmedModel.isEmpty ? activePreset.defaultModelID : trimmedModel
                        let isAgentMode = teacher.voiceSettings.lessonProviderMode == .remoteAgent
                        let isDemoScript = teacher.isDemoScriptCourseActive

                        Menu {
                            Section(
                                isAgentMode
                                    ? "当前：\(activePreset.shortName)\(activeModelID.isEmpty ? "" : " · \(activeModelID)")（\(teacher.isRemoteAgentReachable ? "已连接" : "未连接")）"
                                    : "当前：演示课（脚本 · 离线确定性 · 免 Key）"
                            ) {
                                Button(action: { teacher.showingAIOnboarding = true }) {
                                    Label("连接 AI 老师（快速配置模型与 Key）…", systemImage: "sparkles")
                                }

                                Button(action: { teacher.setLessonProviderMode(.scriptedOffline) }) {
                                    Label(
                                        "演示课（脚本 · 离线确定性）",
                                        systemImage: !isAgentMode ? "checkmark" : "bolt.slash"
                                    )
                                }

                                if isAgentMode {
                                    Button(action: { teacher.refreshRemoteAgentStatus(activeVerify: true) }) {
                                        Label("重新检测连通性 (\(activePreset.shortName))", systemImage: "arrow.clockwise")
                                    }
                                }
                            }

                            Menu("切换云端 / 本地模型服务商") {
                                ForEach(CloudLLMProviderCatalog.allPresets) { preset in
                                    Button(action: {
                                        var next = teacher.voiceSettings
                                        next.lessonProviderMode = .remoteAgent
                                        next.applyCloudProviderPreset(preset)
                                        teacher.saveVoiceSettings(next)
                                        let needsKey = preset.requiresAPIKey
                                            && next.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                            && next.sessionToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        if CloudLLMProviderCatalog.isCustomPreset(preset.id) || needsKey {
                                            teacher.showingVoiceSettings = true
                                        }
                                    }) {
                                        Label(
                                            "\(preset.shortName)（\(preset.badge)）",
                                            systemImage: (isAgentMode && activePreset.id == preset.id) ? "checkmark" : "cpu"
                                        )
                                    }
                                }
                            }

                            if isAgentMode && !activePreset.models.isEmpty {
                                Menu("切换模型 (\(activePreset.shortName))") {
                                    ForEach(activePreset.models) { model in
                                        Button(action: {
                                            var next = teacher.voiceSettings
                                            next.llmProviderID = activePreset.id
                                            next.llmModel = model.id
                                            teacher.saveVoiceSettings(next)
                                        }) {
                                            Label(
                                                model.displayName,
                                                systemImage: activeModelID == model.id ? "checkmark" : "sparkles"
                                            )
                                        }
                                    }
                                }
                            }

                            Divider()

                            Button(action: { teacher.showingVoiceSettings = true }) {
                                Label("配置 API Key 与模型设置…", systemImage: "slider.horizontal.3")
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(
                                        !isAgentMode
                                            ? CodexTheme.accent
                                            : (teacher.isRemoteAgentReachable ? CodexTheme.violet : CodexTheme.amber)
                                    )
                                    .frame(width: 6, height: 6)
                                Text(
                                    !isAgentMode
                                        ? "演示课（脚本）"
                                        : (isDemoScript ? "Agent · 缺 Key" : "Agent · \(activePreset.shortName)")
                                )
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(
                                    !isAgentMode
                                        ? CodexTheme.amberSoft
                                        : (teacher.isRemoteAgentReachable ? CodexTheme.violetSoft : CodexTheme.amberSoft)
                                )
                            )
                            .overlay(Capsule().stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(
                            isAgentMode
                                ? "当前：\(activePreset.name)\(activeModelID.isEmpty ? "" : " · \(activeModelID)")\n\(teacher.remoteAgentStatusText)"
                                : "点击切换教学引擎、云端大模型服务商或配置 API Key"
                        )

                        Button(action: { teacher.showingTopRightProsodyPopover.toggle() }) {
                            HStack(spacing: 5) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(CodexTheme.accent)
                                Text("语音调节 · \(String(format: "%.2gx", teacher.voiceSettings.speechRate)) · \(teacher.voiceSettings.tonePresetName)")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(CodexTheme.textPrimary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .fixedSize()
                            .background(Capsule().fill(CodexTheme.accentSoft))
                            .overlay(Capsule().stroke(CodexTheme.accent.opacity(0.55), lineWidth: 1.25))
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $teacher.showingTopRightProsodyPopover, arrowEdge: .bottom) {
                            VoiceProsodyPopoverView(teacher: teacher)
                                .preferredColorScheme(.light)
                                .environment(\.colorScheme, .light)
                        }

                        HStack(spacing: 4) {
                            Button(action: { teacher.prevStep() }) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle((!teacher.started || teacher.stepIndex <= 0) ? CodexTheme.textTertiary : CodexTheme.textPrimary)
                                    .frame(width: 24, height: 24)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(CodexTheme.controlBorder, lineWidth: 1.15))
                            }
                            .buttonStyle(.plain)
                            .disabled(!teacher.started || teacher.stepIndex <= 0)
                            .help("上一步")

                            Menu {
                                ForEach(Array(teacher.currentSteps.enumerated()), id: \.offset) { idx, st in
                                    Button(action: { teacher.jumpToStep(idx) }) {
                                        HStack {
                                            Text("\(idx + 1). \(st.phase)")
                                            if teacher.started && idx == teacher.stepIndex {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(String(format: "%02d", min(teacher.stepIndex + 1, max(1, teacher.currentSteps.count))))
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Text("/")
                                        .font(.system(size: 12))
                                        .foregroundStyle(CodexTheme.textTertiary)
                                    Text(String(format: "%02d", max(1, teacher.currentSteps.count)))
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.controlBg))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(CodexTheme.controlBorder, lineWidth: 1.15))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .help("点击直达任意课堂步骤")

                            Button(action: { teacher.nextStep() }) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(!teacher.started ? CodexTheme.textTertiary : CodexTheme.textPrimary)
                                    .frame(width: 24, height: 24)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(CodexTheme.controlBorder, lineWidth: 1.15))
                            }
                            .buttonStyle(.plain)
                            .disabled(!teacher.started)
                            .help("下一步")
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color(hex: 0xE4E4E7))
                                    .frame(height: 5)
                                Capsule()
                                    .fill(CodexTheme.accent)
                                    .frame(width: geo.size.width * CGFloat(teacher.progress), height: 5)
                                    .animation(.easeOut(duration: 0.25), value: teacher.progress)
                            }
                        }
                        .frame(width: 84, height: 5)
                    }
                }

                // Configurable Pluggable Module Tab Bar
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(teacher.enabledModules) { mod in
                                Button(action: { teacher.activeModule = mod }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: mod.icon)
                                            .font(.system(size: 11, weight: teacher.activeModule == mod ? .bold : .medium))
                                        Text(mod.displayTitle)
                                            .font(.system(size: 12, weight: teacher.activeModule == mod ? .bold : .medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(teacher.activeModule == mod ? CodexTheme.textPrimary : CodexTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .fixedSize()
                                    .background(
                                        RoundedRectangle(cornerRadius: 7)
                                            .fill(teacher.activeModule == mod ? Color.white : Color.clear)
                                            .shadow(color: Color.black.opacity(teacher.activeModule == mod ? 0.08 : 0), radius: 3, y: 1)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(teacher.activeModule == mod ? CodexTheme.controlBorder : Color.clear, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                    }
                    .background(RoundedRectangle(cornerRadius: 9).fill(CodexTheme.surfaceSecondary))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))

                    Button(action: { teacher.showingModulePicker = true }) {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.below.square.and.square.filled")
                                .font(.system(size: 11, weight: .semibold))
                            Text("＋ 模块")
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                    }
                    .buttonStyle(.plain)
                    .help("勾选或增删当前学科的功能模块")
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .background(Color.white)

            Rectangle()
                .fill(CodexTheme.border)
                .frame(height: 1)

            // Active Module Content Area
            if teacher.activeModule == .knowledgeMap {
                KnowledgeGraphView(teacher: teacher)
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CodexTheme.canvasBg)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        moduleContent
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(CodexTheme.canvasBg)
            }

            Rectangle()
                .fill(CodexTheme.border)
                .frame(height: 1)

            // Bottom Voice-First Immersive Reply Bar
            ImmersiveVoiceReplyBar(teacher: teacher)
        }
    }

    @ViewBuilder
    private var moduleContent: some View {
        switch teacher.activeModule {
        case .current:
            currentPanel
        case .knowledgeMap:
            KnowledgeGraphView(teacher: teacher)
        case .questions:
            questionsPanel
        case .vocabTest:
            VocabTestView(teacher: teacher)
        case .englishReading:
            EnglishReadingView(teacher: teacher)
        case .musicTheory:
            MusicTheoryView(teacher: teacher)
        case .songPractice:
            SongPracticeView(teacher: teacher)
        case .formulaLab:
            FormulaLabView(teacher: teacher)
        case .lawLab:
            LawLabView(teacher: teacher)
        case .artLab:
            ArtLabView(teacher: teacher)
        case .geoLab:
            GeoLabView(teacher: teacher)
        case .chineseLab:
            ChineseLabView(teacher: teacher)
        case .article:
            articlePanel
        case .notes:
            notesPanel
        case .files:
            filesPanel
        }
    }

    // MARK: - 1. Current Explanation Panel (Focused Classroom Stage)

    private var currentPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !teacher.isCourseReady {
                VStack(alignment: .leading, spacing: 12) {
                    Text("《\(teacher.currentCourse.name)》尚未配置学习资料")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("老师不会凭空开讲，请先选择内置资料或导入本地讲义，再开始一对一语音课。")
                        .font(.system(size: 13))
                        .foregroundStyle(CodexTheme.textSecondary)
                    Button(action: { teacher.showingCourseSetup = true }) {
                        Label("选择学习资料", systemImage: "square.stack.3d.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(CodexTheme.border, lineWidth: 1))
            } else if !teacher.started {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("准备开始上课")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                        Spacer()
                        Text("\(teacher.materialChapters.count) 章 · \(teacher.materialChapters.reduce(0) { $0 + $1.sections.count }) 节")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CodexTheme.textTertiary)
                    }

                    Text(teacher.startFromBeginning
                         ? "从第 1 章第 1 节系统开讲"
                         : "从第 \(teacher.selectedChapterIndex + 1) 章第 \(teacher.selectedSectionIndex + 1) 节切入")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)

                    Text("已装载 \(teacher.courseMaterials.count) 份《\(teacher.currentCourse.name)》学习资料，准备好了随时开讲。")
                        .font(.system(size: 13))
                        .foregroundStyle(CodexTheme.textSecondary)

                    HStack(spacing: 12) {
                        Button(action: { teacher.startLesson() }) {
                            Label(teacher.lastSessionSummary == nil ? "开始一对一语音课" : "重新开课", systemImage: "play.fill")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.activeModule = .files }) {
                            Text("切换章节起点")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(CodexTheme.border, lineWidth: 1))

                if let summary = teacher.lastSessionSummary {
                    CollapsibleSection("上次结课诊断 · \(summary.gradedTurns > 0 ? "答对率 \(summary.accuracyText)" : "已收官")", systemImage: "chart.bar.doc.horizontal") {
                        PostClassDiagnosticCard(teacher: teacher, summary: summary)
                    }
                }
            } else {
                // Active 1-on-1 Class Hero: Full-width teaching stage first, compact chalkboard & collapsed tools below
                VStack(alignment: .leading, spacing: 14) {
                    activeTeacherStageCard
                    activeChalkboardCard
                    LiveVerificationSandboxCard(teacher: teacher)
                }
            }
        }
    }

    private var activeTeacherStageCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Minimal single-line phase header + secondary "辅助" menu
            HStack(spacing: 8) {
                Circle()
                    .fill(teacher.isThinking ? CodexTheme.violet : (teacher.awaiting ? CodexTheme.amber : CodexTheme.accent))
                    .frame(width: 7, height: 7)

                Text(teacher.current.phase)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
                    .lineLimit(1)

                Text(
                    teacher.isThinking
                        ? "· 思考中"
                        : (teacher.currentQuestionAttemptCount > 0
                            ? "· 第 \(teacher.currentQuestionAttemptCount + 1) 轮引导"
                            : (teacher.awaiting ? "· 等你回答" : "· 讲解中"))
                )
                .font(.system(size: 11.5))
                .foregroundStyle(CodexTheme.textTertiary)
                .lineLimit(1)

                Spacer(minLength: 8)

                Menu {
                    Button("💡 换个生活类比讲解") { teacher.explainWithAnalogy() }
                    Button("🧩 补 10 分钟前置概念") { teacher.triggerPrerequisite() }
                    Button("🗣 换我用费曼法复述") { teacher.startFeynmanRetell() }
                    Button("🎯 抽查下一个薄弱点") { teacher.quizNextWeakNode() }
                    Divider()
                    Button("打开关系图谱") {
                        if !teacher.enabledModules.contains(.knowledgeMap) {
                            teacher.toggleModule(.knowledgeMap)
                        }
                        teacher.activeModule = .knowledgeMap
                    }
                    if !teacher.sessionMessages.isEmpty {
                        Divider()
                        Button("清空本节对话记录", role: .destructive) {
                            teacher.clearSessionDialogue()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("课堂辅助")
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(CodexTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.controlBg))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 24)
            .frame(height: 40)
            .background(Color(hex: 0xFAFBFC))

            Rectangle()
                .fill(CodexTheme.border.opacity(0.65))
                .frame(height: 1)

            // Main Teacher Speech & Interactive Content Hero
            VStack(alignment: .leading, spacing: 15) {
                if !teacher.customQuestionPrompt.isEmpty {
                    let quizLabel: String = {
                        if teacher.activeNodeQuizID != nil { return "节点抽查" }
                        if teacher.activeDueWrongQuestionID != nil { return "错题重清" }
                        if teacher.currentBoard.first?.contains("费曼") == true { return "费曼复述" }
                        return "互动追问"
                    }()
                    HStack(alignment: .top, spacing: 10) {
                        Rectangle()
                            .fill(CodexTheme.violet)
                            .frame(width: 2.5)
                            .cornerRadius(1.5)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(quizLabel)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(CodexTheme.violet)
                                Spacer()
                                Button("返回主线") { teacher.exitCustomQuiz() }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }
                            Text(teacher.customQuestionPrompt)
                                .font(.system(size: 13))
                                .foregroundStyle(CodexTheme.textPrimary)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.violetSoft.opacity(0.55)))
                }

                if let feedback = teacher.lastTurnFeedback {
                    TurnFeedbackBannerView(feedback: feedback)
                }

                Text(teacher.spokenText.isEmpty ? teacher.current.speech : teacher.spokenText)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(CodexTheme.textPrimary)
                    .lineSpacing(8)
                    .fixedSize(horizontal: false, vertical: true)

                if !teacher.current.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        Rectangle()
                            .fill(CodexTheme.accent.opacity(0.65))
                            .frame(width: 2.5)
                            .cornerRadius(1.5)
                        Text(teacher.current.caption)
                            .font(.system(size: 13.5))
                            .lineSpacing(5)
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(.vertical, 2)
                }

                if teacher.showingPrerequisiteCard {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("前置概念补漏 · \(teacher.current.prerequisiteTitle)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                        Text(teacher.current.prerequisiteSpeech)
                            .font(.system(size: 12.5))
                            .lineSpacing(4.5)
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.blueSoft.opacity(0.55)))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)

            // Embedded Socratic Dialogue History (same stage container, quiet flat rows)
            if !teacher.sessionMessages.isEmpty {
                Rectangle()
                    .fill(CodexTheme.border.opacity(0.55))
                    .frame(height: 1)

                VStack(alignment: .leading, spacing: 8) {
                    Text("课堂对话 · 近 \(min(8, teacher.sessionMessages.count)) 轮")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CodexTheme.textTertiary)

                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(teacher.sessionMessages.suffix(8))) { entry in
                                    let isTutor = entry.role == "tutor"
                                    let hitConcepts = isTutor ? [] : teacher.activeExpectedKeywords.filter { kw in
                                        kw.count >= 2 && entry.content.localizedCaseInsensitiveContains(kw)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(isTutor ? "老师" : "我")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(isTutor ? CodexTheme.accent : CodexTheme.amber)
                                                .frame(width: 28, alignment: .leading)

                                            Text(entry.content)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(CodexTheme.textPrimary)
                                                .lineSpacing(4)
                                                .frame(maxWidth: .infinity, alignment: .leading)

                                            if isTutor {
                                                Button(action: { teacher.replayDialogue(entry.content) }) {
                                                    Image(systemName: "speaker.wave.2")
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(CodexTheme.textTertiary)
                                                }
                                                .buttonStyle(.plain)
                                                .help("重听这句")
                                            }
                                        }

                                        if !hitConcepts.isEmpty {
                                            Text("命中：\(hitConcepts.prefix(4).joined(separator: " · "))")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(CodexTheme.accent)
                                                .padding(.leading, 36)
                                        }
                                    }
                                    .id(entry.id)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 10)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(isTutor ? Color(hex: 0xF8FAFC) : Color.white))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(isTutor ? Color.clear : CodexTheme.borderSubtle.opacity(0.6), lineWidth: 1)
                                    )
                                }
                            }
                        }
                        .frame(maxHeight: 210)
                        .onChange(of: teacher.sessionMessages.count) { _ in
                            if let last = teacher.sessionMessages.last {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    proxy.scrollTo(last.id, anchor: .bottom)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(Color(hex: 0xFAFBFC))
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CodexTheme.border, lineWidth: 1))
    }

    private var activeChalkboardCard: some View {
        let totalLines = teacher.currentBoard.count
        let revealedLines = min(teacher.boardRevealCount, totalLines)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isBoardCollapsed.toggle()
                    }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                        Text("实时板书")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textSecondary)

                        if totalLines > 0 {
                            Text("\(revealedLines)/\(totalLines)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(CodexTheme.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)

                if teacher.hiddenBoardLineCount > 0 {
                    Text("待写 \(teacher.hiddenBoardLineCount) 行")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CodexTheme.blueSoft))
                }

                Spacer()

                if !isBoardCollapsed && !teacher.currentBoard.isEmpty && !teacher.showBoardHistory {
                    Text("点行可反问")
                        .font(.system(size: 10))
                        .foregroundStyle(CodexTheme.textTertiary)
                }

                if teacher.hiddenBoardLineCount > 0 {
                    Button(action: { teacher.revealEntireBoard() }) {
                        Text("全部展开")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                    }
                    .buttonStyle(.plain)
                    .help("不想等逐行揭示时，一次性展开全部推导")
                }

                Button(action: {
                    if isBoardCollapsed { isBoardCollapsed = false }
                    teacher.showBoardHistory.toggle()
                }) {
                    Image(systemName: teacher.showBoardHistory ? "clock.fill" : "clock")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(teacher.showBoardHistory ? CodexTheme.blue : CodexTheme.textTertiary)
                }
                .buttonStyle(.plain)
                .help("回看本课每一步的板书记录（\(teacher.boardSnapshots.count) 步）")

                Button(action: {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isBoardCollapsed.toggle()
                    }
                }) {
                    Image(systemName: isBoardCollapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CodexTheme.textTertiary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(isBoardCollapsed ? "展开实时板书" : "收起实时板书")
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Color(hex: 0xF8FAFC))

            if !isBoardCollapsed {
                Rectangle()
                    .fill(CodexTheme.border.opacity(0.55))
                    .frame(height: 1)

                if teacher.showBoardHistory {
                    boardHistoryList
                } else if teacher.currentBoard.isEmpty {
                    Text("讲解推进时，核心推导会一行一行同步写在这里。点任意一行可以说「这一步没懂」。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0xFBFDFE))
                } else if teacher.currentBoard.count <= 5 {
                    boardLinesColumn
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0xFBFDFE))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            boardLinesColumn
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 156)
                        .onChange(of: teacher.boardRevealCount) { newValue in
                            guard newValue > 0 else { return }
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(max(0, newValue - 1), anchor: .bottom)
                            }
                        }
                    }
                    .background(Color(hex: 0xFBFDFE))
                }
            }
        }
        .background(Color(hex: 0xFBFDFE))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border.opacity(0.85), lineWidth: 1))
    }

    private var boardLinesColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(teacher.currentBoard.enumerated()), id: \.offset) { idx, line in
                let isRevealed = idx < teacher.boardRevealCount
                BoardLineRow(
                    index: idx,
                    line: line,
                    isRevealed: isRevealed,
                    isHighlighted: teacher.isBoardLineHighlighted(idx),
                    isStruck: teacher.isBoardLineStruck(idx),
                    emphasisTerms: teacher.boardEmphasisTerms,
                    onAskStep: { teacher.askAboutBoardLine(idx) }
                )
                .id(idx)
            }

            if teacher.hiddenBoardLineCount > 0 {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).scaleEffect(0.65)
                    Text("老师正在边讲边写…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                }
                .padding(.leading, 24)
                .padding(.top, 2)
            }
        }
    }

    private var boardHistoryList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 8) {
                if teacher.boardSnapshots.isEmpty {
                    Text("本课还没有板书记录。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textTertiary)
                } else {
                    ForEach(Array(teacher.boardSnapshots.enumerated().reversed()), id: \.element.id) { _, snap in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(snap.title)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CodexTheme.blue)
                            ForEach(Array(snap.lines.enumerated()), id: \.offset) { _, line in
                                Text(line.isEmpty ? " " : line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.border.opacity(0.75), lineWidth: 1))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 164)
        .background(Color(hex: 0xF8FAFC))
    }

    // MARK: - 2. Wrong Questions Queue Panel

    private var questionsPanel: some View {
        WrongQuestionsQueuePanelView(teacher: teacher)
    }

    // MARK: - 3. Deep Reading Article Panel

    private var articlePanel: some View {
        let art = teacher.currentCourse.article
        return Card {
            LabelView(text: "配套精讲讲义", badge: art.badge, badgeColor: CodexTheme.accent)

            Text(art.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(CodexTheme.textPrimary)

            VStack(alignment: .leading, spacing: 14) {
                Text(art.intro)
                    .font(.system(size: 14))
                    .lineSpacing(6)
                    .foregroundStyle(CodexTheme.textSecondary)

                ForEach(art.sections) { sec in
                    Text(sec.heading)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text(sec.body)
                        .font(.system(size: 14))
                        .lineSpacing(6)
                        .foregroundStyle(CodexTheme.textSecondary)
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CodexTheme.blue)

                    Text(art.takeaway)
                        .font(.system(size: 13, weight: .medium))
                        .lineSpacing(5)
                        .foregroundStyle(Color(hex: 0x1E40AF))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.blueSoft))

                Text("边界与拓展提示：\(art.boundaryNote)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textTertiary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 4. Built-in Dual-Link Note Workbench, Terminal Board & R5 Verification Sandbox

    private var notesPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            MarkdownNotesWorkspaceView(teacher: teacher)

            CollapsibleSection("课堂黑板实录 · \(teacher.revealedBoardLines.count)/\(teacher.currentBoard.count) 行", systemImage: "terminal") {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: 0xFF5F56)).frame(width: 9, height: 9)
                            Circle().fill(Color(hex: 0xFFBD2E)).frame(width: 9, height: 9)
                            Circle().fill(Color(hex: 0x27C93F)).frame(width: 9, height: 9)
                        }
                        Spacer()
                        Text("tutor-board ~ \(teacher.currentCourse.id)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color(hex: 0x94A3B8))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Color(hex: 0x18181B))

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(teacher.revealedBoardLines.enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .top, spacing: 12) {
                                Text(String(format: "%2d", index + 1))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(Color(hex: 0x52525B))
                                    .frame(width: 20, alignment: .trailing)

                                Text(styledTerminalLine(line))
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .lineSpacing(4)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0x09090B))
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0x27272A), lineWidth: 1))
            }
        }
    }

    private func styledTerminalLine(_ line: String) -> AttributedString {
        var str = AttributedString(line)
        if line.hasPrefix("$") {
            str.foregroundColor = Color(hex: 0x38BDF8)
        } else if line.contains("✅") || line.contains("💡") {
            str.foregroundColor = Color(hex: 0x34D399)
        } else if line.hasPrefix("//") {
            str.foregroundColor = Color(hex: 0x71717A)
        } else if line.contains("：") || line.contains("🧩") || line.contains("⚠️") {
            str.foregroundColor = Color(hex: 0xFBBF24)
        } else {
            str.foregroundColor = Color(hex: 0xE4E4E7)
        }
        return str
    }

    // MARK: - 5. Resources & Course Pack Panel

    private var filesPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                LabelView(
                    text: "开课准备台 · 预置资料库与章节起点选择",
                    badge: teacher.isCourseReady ? "已就绪 · \(teacher.materialChapters.count) 章" : "请先选资料或导入文件",
                    badgeColor: teacher.isCourseReady ? CodexTheme.accent : CodexTheme.amber
                )
                Text("切换新学科时不自动开讲：你可以先一键装载预置资料包（如四级/六级高频词、纽约时报百日外刊、宋代山水画、民法典案例等）或导入本地讲义，再选择从头开始或指定从某章某节开讲。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PreparedMaterialLibrary.packs(for: teacher.currentCourse.category) + PreparedMaterialLibrary.all.prefix(6)) { pack in
                            Button(action: { teacher.addPreparedMaterial(pack) }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(pack.badge)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(CodexTheme.accent)
                                        Spacer()
                                        Text("\(pack.chapters.count)章")
                                            .font(.system(size: 10))
                                            .foregroundStyle(CodexTheme.textSecondary)
                                    }
                                    Text(pack.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(pack.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(10)
                                .frame(width: 215, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !teacher.materialChapters.isEmpty {
                    Divider()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Button(action: { teacher.chooseStartFromBeginning() }) {
                                Text(teacher.startFromBeginning ? "✓ 从第1章从头开讲" : "从第1章从头开讲")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(teacher.startFromBeginning ? .white : CodexTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .fixedSize()
                                    .background(RoundedRectangle(cornerRadius: 7).fill(teacher.startFromBeginning ? CodexTheme.accent : CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(teacher.startFromBeginning ? CodexTheme.accent : CodexTheme.controlBorder, lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)

                            Menu {
                                ForEach(Array(teacher.materialChapters.enumerated()), id: \.element.id) { cIdx, ch in
                                    Section("第 \(cIdx + 1) 章 · \(ch.title)") {
                                        ForEach(Array(ch.sections.enumerated()), id: \.offset) { sIdx, sec in
                                            Button("第 \(sIdx + 1) 节 · \(sec)") {
                                                teacher.chooseStart(chapterIndex: cIdx, sectionIndex: sIdx)
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Text(teacher.startFromBeginning ? "自定义选择章/节起点 ▾" : "当前起点：第\(teacher.selectedChapterIndex + 1)章第\(teacher.selectedSectionIndex + 1)节 ▾")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            Button(action: { teacher.startLesson() }) {
                                Text("▶ 按所选起点正式开课")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .fixedSize()
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x0F172A)))
                            }
                            .buttonStyle(.plain)

                            Button(action: { teacher.reprepareLessonWithAI() }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 10.5))
                                    Text("用 AI 重新备课")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(CodexTheme.blue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .fixedSize()
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.blueSoft))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.blue.opacity(0.45), lineWidth: 1.15))
                            }
                            .buttonStyle(.plain)
                            .help("按资料重新编排本课步骤（会替换现有手写教学脚本）")
                        }
                    }

                    Text("开课默认沿用本课已有的手写教学脚本；只有本课尚无脚本，或你主动点「用 AI 重新备课」时才会用资料模板覆盖。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                }
            }

            Card(accent: true) {
                HStack(spacing: 8) {
                    LabelView(text: "本课学习资料库", badge: "\(teacher.currentCourse.resources.count) 份资料", badgeColor: CodexTheme.accent)
                    Spacer()
                    if !teacher.lessonPlanBadge.isEmpty {
                        Text(teacher.lessonPlanBadge)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(teacher.lessonPlanDegraded ? CodexTheme.amber : CodexTheme.violet)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(teacher.lessonPlanDegraded ? CodexTheme.amberSoft : CodexTheme.violetSoft))
                    } else if teacher.isDemoScriptCourseActive {
                        Button(action: { teacher.showingAIOnboarding = true }) {
                            Text("演示课（脚本）· 连接 AI 老师")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.amber)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.amberSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("导入本地讲义（.md / .txt / .pdf）或代码文件后，系统会自动抽取章节与概念，在「知识点梳理」模块生成可视化思维导图。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                VStack(spacing: 8) {
                    ForEach(teacher.currentCourse.resources) { item in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(hex: 0xF4F4F6))
                                    .frame(width: 36, height: 36)
                                Text(icon(for: item.name))
                                    .font(.system(size: 16))
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                Text("\(item.kind) · \(item.note)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }

                            Spacer()

                            Button("查看导图") {
                                if !teacher.enabledModules.contains(.knowledgeMap) {
                                    teacher.toggleModule(.knowledgeMap)
                                }
                                teacher.activeModule = .knowledgeMap
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Button(action: { teacher.importFiles() }) {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text("导入资料并自动梳理知识点…")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .fixedSize()
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.generateLessonFromKnowledgeMap() }) {
                            HStack(spacing: 5) {
                                Image(systemName: "waveform.badge.plus")
                                    .font(.system(size: 12))
                                Text("将资料导图一键转为语音课")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(CodexTheme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .fixedSize()
                            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accentSoft))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.accent.opacity(0.55), lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.exportCoursePack() }) {
                            Text("📤 导出课程包")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .fixedSize()
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.importCoursePack() }) {
                            Text("📥 导入课程包")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .fixedSize()
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.exportStudyReportMarkdown() }) {
                            Text("📝 导出笔记")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .fixedSize()
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func icon(for name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") { return "🖼" }
        if lower.hasSuffix(".java") || lower.hasSuffix(".swift") || lower.hasSuffix(".py") { return "⌘" }
        if lower.hasSuffix(".pdf") { return "📕" }
        return "📄"
    }
}


struct PostClassDiagnosticCard: View {
    @ObservedObject var teacher: Teacher
    let summary: SessionSummary

    var body: some View {
        Card(accent: true) {
            LabelView(
                text: "🎓 今日一对一结课诊断报告 · \(summary.courseName)",
                badge: summary.gradedTurns > 0 ? "答对率 \(summary.accuracyText)" : "本节已收官",
                badgeColor: CodexTheme.accent
            )

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                DiagnosticStatCell(title: "互动答对", value: "\(summary.correctTurns)/\(summary.gradedTurns)", tint: CodexTheme.accent)
                DiagnosticStatCell(title: "本节点亮", value: "+\(summary.litNodeCount)", tint: CodexTheme.blue)
                DiagnosticStatCell(title: "节点掌握", value: "\(summary.mastered) / \(summary.mastered + summary.review + summary.unlearned)", tint: CodexTheme.violet)
                DiagnosticStatCell(title: "未清错题", value: "\(summary.dueWrongCount) 道", tint: summary.dueWrongCount > 0 ? CodexTheme.amber : CodexTheme.accent)
            }

            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(CodexTheme.blue)
                    .frame(width: 3)
                    .cornerRadius(1.5)
                Text("下一步建议：\(summary.nextPlan)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(CodexTheme.textPrimary)
                    .lineSpacing(4)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.blueSoft))

            if !summary.weakNodes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("薄弱锚点（点一下直接发起语音抽查）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.textSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(summary.weakNodes, id: \.id) { weak in
                                Button(action: {
                                    if let node = teacher.findNode(id: weak.id, in: teacher.currentCourse.knowledgeRoot) {
                                        teacher.quizKnowledgeNode(node)
                                    } else {
                                        teacher.quizNextWeakNode()
                                    }
                                }) {
                                    Label("抽查：\(weak.title)", systemImage: "scope")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.amber)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(CodexTheme.amberSoft))
                                        .overlay(Capsule().stroke(CodexTheme.amber.opacity(0.5), lineWidth: 1.15))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button(action: { teacher.quizNextWeakNode() }) {
                    Label("🎯 抽查下一个薄弱点", systemImage: "target")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.violet))
                }
                .buttonStyle(.plain)

                Button(action: { teacher.exportStudyReportMarkdown() }) {
                    Label("📝 导出今日学习报告", systemImage: "doc.text")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                }
                .buttonStyle(.plain)

                if summary.dueWrongCount > 0 {
                    Button(action: { teacher.activeModule = .questions }) {
                        Text("去清错题 →")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.amber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.amberSoft))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.amber.opacity(0.5), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct DiagnosticStatCell: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(CodexTheme.textSecondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.08)))
    }
}

/// A single chalkboard line: fades in as the tutor "writes" it, honors highlight / emphasis /
/// red-pen strike annotations, and can be tapped to ask "I didn't follow this step".
struct BoardLineRow: View {
    let index: Int
    let line: String
    let isRevealed: Bool
    let isHighlighted: Bool
    let isStruck: Bool
    let emphasisTerms: [String]
    let onAskStep: () -> Void

    @State private var isHovering = false

    private var textColor: Color {
        if isStruck { return Color(hex: 0xB91C1C) }
        if isHighlighted { return Color(hex: 0x92400E) }
        return Color(hex: 0x1E293B)
    }

    private var backgroundColor: Color {
        if isStruck { return Color(hex: 0xFEE2E2) }
        if isHighlighted { return Color(hex: 0xFEF3C7) }
        return .clear
    }

    private var attributedLine: AttributedString {
        var attr = AttributedString(line.isEmpty ? " " : line)
        for term in emphasisTerms where !term.isEmpty {
            var searchStart = attr.startIndex
            while let range = attr[searchStart...].range(of: term) {
                attr[range].font = .system(size: 12, weight: .bold, design: .monospaced)
                attr[range].foregroundColor = CodexTheme.accent
                searchStart = range.upperBound
                if searchStart >= attr.endIndex { break }
            }
        }
        return attr
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(isRevealed ? Color(hex: 0x94A3B8) : Color(hex: 0xCBD5E1))
                .frame(width: 16, alignment: .trailing)

            Text(attributedLine)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(textColor)
                .strikethrough(isStruck, color: CodexTheme.red)
                .lineSpacing(3.5)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isRevealed && isHovering {
                Text("这一步没懂")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.blue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(CodexTheme.blueSoft))
                    .fixedSize()
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isHovering && isRevealed ? Color(hex: 0xE2E8F0).opacity(0.55) : backgroundColor)
        )
        .overlay(alignment: .leading) {
            if isHighlighted || isStruck {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isStruck ? CodexTheme.red : CodexTheme.amber)
                    .frame(width: 2.5)
                    .padding(.vertical, 2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            guard isRevealed else { return }
            isHovering = hovering
        }
        .onTapGesture {
            guard isRevealed, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            onAskStep()
        }
        .opacity(isRevealed ? 1 : 0)
        .blur(radius: isRevealed ? 0 : 4)
        .animation(.easeOut(duration: 0.24), value: isRevealed)
        .help(isRevealed ? "点击这一行，让老师单独拆解「\(line.prefix(28))」" : "老师正在写这一行…")
    }
}

struct AudioLevelMeterView: View {
    let level: CGFloat
    let isRecording: Bool
    let isHoldingThought: Bool

    private let weights: [CGFloat] = [0.45, 0.78, 1.0, 0.72, 0.50]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(weights.enumerated()), id: \.offset) { _, weight in
                let barHeight = isRecording
                    ? max(4, min(16, 4 + level * 12 * weight))
                    : 4
                Capsule()
                    .fill(isHoldingThought ? CodexTheme.violet : (isRecording ? CodexTheme.amber : CodexTheme.textTertiary.opacity(0.45)))
                    .frame(width: 2.5, height: barHeight)
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
        .frame(height: 16)
    }
}

struct ImmersiveVoiceReplyBar: View {
    @ObservedObject var teacher: Teacher

    var body: some View {
        let trimmedAnswer = teacher.answerText.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: 8) {
            // Top row: Voice Mode Switcher + Live Speech Status & Meter + Primary Action
            HStack(spacing: 8) {
                // Mode toggle pill: Auto Hands-Free vs Push-To-Talk
                Menu {
                    ForEach(VoiceReplyMode.allCases) { mode in
                        Button(action: { teacher.setVoiceReplyMode(mode) }) {
                            HStack {
                                Text(mode.rawValue)
                                if teacher.voiceReplyMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: teacher.voiceReplyMode == .autoHandsFree ? "waveform.badge.mic" : "hand.tap.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                        Text(teacher.voiceReplyMode.shortName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Center Voice Live Transcript + Waveform + Thought Countdown Capsule
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if teacher.speechInput.isRecording {
                            AudioLevelMeterView(
                                level: teacher.speechInput.audioLevel,
                                isRecording: true,
                                isHoldingThought: teacher.isHoldingThought
                            )
                        } else {
                            Circle()
                                .fill(teacher.isThinking ? CodexTheme.violet : (teacher.awaiting ? CodexTheme.accent : CodexTheme.textTertiary))
                                .frame(width: 8, height: 8)
                        }

                        if teacher.isThinking {
                            Text("老师正在认真听并推敲…")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.violet)
                                .lineLimit(1)
                        } else if !trimmedAnswer.isEmpty {
                            Text(teacher.isHoldingThought ? "💭 暂存思路：「\(trimmedAnswer)」" : "🎙 识别中：「\(trimmedAnswer)」")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .lineLimit(1)
                        } else if teacher.speechInput.isRecording {
                            Text(teacher.isHoldingThought
                                 ? "思考缓冲中 · 不自动提交，想好了再继续说"
                                 : (teacher.voiceReplyMode == .autoHandsFree ? "我在听你说（停顿思考也会尽量等你）" : "正在收音…（说完再按 Space 或点提交）"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(teacher.isHoldingThought ? CodexTheme.violet : CodexTheme.textPrimary)
                                .lineLimit(1)
                        } else if teacher.awaiting {
                            Text("轮到你了：开口回答、按住 Space 说话，或点下方线索")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(CodexTheme.textPrimary)
                                .lineLimit(1)
                        } else {
                            Text("语音互动中 · 点「开口回答」或按 Space 随时介入")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.textSecondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }

                    if teacher.speechInput.isRecording && teacher.voiceReplyMode == .autoHandsFree && (teacher.isHoldingThought || teacher.silenceCountdownProgress > 0.04) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(CodexTheme.border.opacity(0.45))
                                    .frame(height: 3)
                                Capsule()
                                    .fill(teacher.isHoldingThought ? CodexTheme.violet : CodexTheme.amber)
                                    .frame(
                                        width: teacher.isHoldingThought
                                            ? geo.size.width
                                            : max(6, geo.size.width * CGFloat(max(0, min(1, 1.0 - teacher.silenceCountdownProgress)))),
                                        height: 3
                                    )
                                    .animation(.linear(duration: 0.08), value: teacher.silenceCountdownProgress)
                            }
                        }
                        .frame(height: 3)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(CodexTheme.inputBg))
                .overlay(
                    RoundedRectangle(cornerRadius: 9).stroke(
                        teacher.isHoldingThought ? CodexTheme.violet : (teacher.speechInput.isRecording ? CodexTheme.amber.opacity(0.85) : CodexTheme.inputBorder),
                        lineWidth: 1.3
                    )
                )

                // Thought-hold button while auto-hands-free recording so thinking pauses never misfire
                if teacher.speechInput.isRecording && teacher.voiceReplyMode == .autoHandsFree {
                    Button(action: { teacher.toggleThoughtHold() }) {
                        HStack(spacing: 4) {
                            Image(systemName: teacher.isHoldingThought ? "play.circle.fill" : "pause.circle.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(teacher.isHoldingThought ? "恢复提交" : "再想一下")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(teacher.isHoldingThought ? .white : CodexTheme.violet)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(teacher.isHoldingThought ? CodexTheme.violet : CodexTheme.violetSoft))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.violet.opacity(0.45), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("暂缓自动提交，留出思考停顿时间")
                }

                // Always-visible primary interactive action button
                if teacher.status == .speaking || teacher.voiceBusy {
                    Button(action: { teacher.bargeInAndListen() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "hand.raised.fill")
                            Text("打断发言")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.red))
                    }
                    .buttonStyle(.plain)
                    .help("点击或按 Space 随时打断老师讲解并开口")
                } else if teacher.isThinking {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("推敲中…")
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.violet)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .fixedSize()
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.violetSoft))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.violet.opacity(0.35), lineWidth: 1))
                } else if !trimmedAnswer.isEmpty {
                    Button(action: { teacher.submitAnswer() }) {
                        HStack(spacing: 4) {
                            Text("立即发送")
                            Image(systemName: "arrow.up.circle.fill")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accent))
                    }
                    .buttonStyle(.plain)
                } else if teacher.speechInput.isRecording {
                    Button(action: { teacher.toggleSpeechRecording() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "stop.circle.fill")
                            Text("说完提交")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.amber))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(action: { teacher.toggleSpeechRecording() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "mic.fill")
                            Text(teacher.started ? "开口回答" : "开口上课")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)
                    .help("点击或按住 Space 说话")
                }

                // Optional toggle for typing fallback (duplicate notes/graph icons removed; use top module bar)
                Button(action: { teacher.showTypingFallback.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 12, weight: .semibold))
                        Text(teacher.showTypingFallback ? "收起键盘" : "打字")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(CodexTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .fixedSize()
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                }
                .buttonStyle(.plain)
                .help("展开或收起备用文字输入框")
            }

            // Minimal quick-help strip + graduated non-spoiling clue button
            if teacher.started || teacher.awaiting || !teacher.customQuestionPrompt.isEmpty {
                HStack(spacing: 8) {
                    SocraticActionChip(icon: QuickClassroomAction.hint.icon, title: QuickClassroomAction.hint.title) {
                        teacher.performQuickClassroomAction(.hint)
                    }
                    SocraticActionChip(icon: QuickClassroomAction.confused.icon, title: QuickClassroomAction.confused.title) {
                        teacher.performQuickClassroomAction(.confused)
                    }

                    Menu {
                        ForEach([QuickClassroomAction.example, .repeatQuestion, .slower, .skip]) { action in
                            Button(action: { teacher.performQuickClassroomAction(action) }) {
                                Label(action.title, systemImage: action.icon)
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("更多帮助")
                                .font(.system(size: 11, weight: .medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(CodexTheme.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(CodexTheme.controlBg))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer(minLength: 8)

                    Text("Space 打断 / 按住说话")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                        .lineLimit(1)

                    if teacher.awaiting {
                        Button(action: { teacher.requestGraduatedHint() }) {
                            HStack(spacing: 4) {
                                Image(systemName: "lightbulb.max")
                                    .font(.system(size: 10.5))
                                Text(teacher.revealedClueCount == 0
                                     ? "阶梯线索 (1/3)"
                                     : (teacher.revealedClueCount < 3 ? "下一层线索 (\(teacher.revealedClueCount + 1)/3)" : "线索已展开"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(CodexTheme.blue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(CodexTheme.blueSoft))
                        }
                        .buttonStyle(.plain)
                        .disabled(teacher.revealedClueCount >= 3)
                        .help("逐级解锁方向线索，绝不代答通关")
                    }
                }
            }

            if !teacher.activeClueText.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.top, 1)
                    Text(teacher.activeClueText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: 0x1E40AF))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text("请自己开口/打字作答")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.blue.opacity(0.85))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.blueSoft.opacity(0.75)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.blue.opacity(0.3), lineWidth: 1))
            }

            // Collapsible Typing Fallback (Hidden by default to preserve voice-first immersion)
            if teacher.showTypingFallback {
                HStack(spacing: 8) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CodexTheme.accent)
                    TextField("备用文字输入：输入回答后按回车提交…", text: $teacher.answerText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .onSubmit { teacher.submitAnswer() }
                    Button(action: { teacher.submitAnswer() }) {
                        Text("提交 ↵")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x0F172A)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.inputBorder, lineWidth: 1.4))
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 11)
        .background(Color.white)
    }
}


// MARK: - Reusable Codex UI Components

struct QuizOptionButton: View {
    let letter: String
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(CodexTheme.controlBg)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(CodexTheme.controlBorder, lineWidth: 1))
                    Text(letter)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CodexTheme.textPrimary)
                }

                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CodexTheme.textPrimary)

                Spacer()

                HStack(spacing: 3) {
                    Image(systemName: "waveform")
                        .font(.system(size: 10))
                    Text("语音作答")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(CodexTheme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(CodexTheme.accentSoft))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
        }
        .buttonStyle(.plain)
    }
}

struct Card<Content: View>: View {
    var accent = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accent ? CodexTheme.accent.opacity(0.55) : CodexTheme.controlBorder.opacity(0.75), lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(0.045), radius: 8, x: 0, y: 2)
    }
}

struct LabelView: View {
    let text: String
    let badge: String
    let badgeColor: Color

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CodexTheme.textTertiary)
            Spacer()
            Text(badge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(badgeColor.opacity(0.12)))
        }
    }
}

struct TimelineRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(CodexTheme.accent)
                .frame(width: 52, alignment: .leading)

            Text(detail)
                .font(.system(size: 12.5))
                .foregroundStyle(CodexTheme.textPrimary)

            Spacer()
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CodexTheme.borderSubtle).frame(height: 1)
        }
    }
}

struct WrongQuestionsQueuePanelView: View {
    @ObservedObject var teacher: Teacher
    @State private var showDismissed = false

    private var activeItems: [WrongQuestionItem] {
        teacher.currentCourse.wrongQuestions.filter { !$0.dismissed }
    }

    private var dismissedItems: [WrongQuestionItem] {
        teacher.currentCourse.wrongQuestions.filter { $0.dismissed }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("R1 / R4 错题隔离复习队列")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("遵循「只记问题，不记答案」与「1→3→7 天连对 3 次正式出队」；不再考的无效考点可直接废除。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()
                    let dueCount = activeItems.filter { $0.isDueForReview() }.count
                    Text("待重清 \(dueCount) · 在队 \(activeItems.count)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(dueCount > 0 ? CodexTheme.amber : CodexTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill((dueCount > 0 ? CodexTheme.amber : CodexTheme.accent).opacity(0.12)))
                }
            }

            if activeItems.isEmpty {
                Card {
                    Text("当前没有待回访错题。课堂中若有跳过或 3 轮引导未通过的知识点，系统会自动加入这里并在内置笔记 `01-错题队列.md` 同步。")
                        .font(.system(size: 13))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
            } else {
                ForEach(activeItems) { item in
                    WrongQuestionCardView(teacher: teacher, item: item)
                }
            }

            if !dismissedItems.isEmpty {
                Card {
                    Button(action: { showDismissed.toggle() }) {
                        HStack {
                            Image(systemName: showDismissed ? "chevron.down" : "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                            Text("🗑 已废除考点（\(dismissedItems.count) 条 · 已移出 R1 队列）")
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer()
                            Text(showDismissed ? "收起" : "展开查看")
                                .font(.system(size: 11))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }
                        .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .buttonStyle(.plain)

                    if showDismissed {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(dismissedItems) { item in
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("\(item.code) · \(item.question)")
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(CodexTheme.textSecondary)
                                        Text("废除说明：\(item.scheduleBadge)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(CodexTheme.textTertiary)
                                    }
                                    Spacer()
                                    Button("恢复进队") {
                                        teacher.restoreWrongQuestion(item)
                                    }
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(CodexTheme.blue)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.blueSoft))
                                    .buttonStyle(.plain)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            }
        }
    }
}

struct WrongQuestionCardView: View {
    @ObservedObject var teacher: Teacher
    let item: WrongQuestionItem
    @State private var showCriteria = false
    @State private var showOptionsHint = false

    private var linkedNode: KnowledgeNode? {
        guard let nid = item.linkedNodeID else { return nil }
        return teacher.findNode(id: nid, in: teacher.currentCourse.knowledgeRoot)
    }

    private var hasAttemptedRecall: Bool {
        teacher.attemptedWrongQuestionIDs.contains(item.id)
    }

    var body: some View {
        Card(accent: !item.resolved) {
            HStack(spacing: 8) {
                Text(item.code)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(CodexTheme.textSecondary)
                    .fixedSize()

                Text("连对 \(item.streakCount)/3 次")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(item.resolved ? CodexTheme.accent : CodexTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .fixedSize()
                    .background(Capsule().fill((item.resolved ? CodexTheme.accent : CodexTheme.blue).opacity(0.12)))

                if let linkedNode {
                    Button(action: {
                        teacher.selectedNodeID = linkedNode.id
                        if !teacher.enabledModules.contains(.knowledgeMap) {
                            teacher.toggleModule(.knowledgeMap)
                        }
                        teacher.activeModule = .knowledgeMap
                        teacher.refreshObsidianGraph()
                    }) {
                        Text("[[\(linkedNode.title)]]")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .foregroundStyle(CodexTheme.violet)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .fixedSize()
                            .background(Capsule().fill(CodexTheme.violetSoft))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                Text(item.scheduleBadge)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .foregroundStyle(item.resolved ? CodexTheme.accent : CodexTheme.amber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .fixedSize()
                    .background(Capsule().fill((item.resolved ? CodexTheme.accent : CodexTheme.amber).opacity(0.12)))
            }

            Text(item.question)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(CodexTheme.textPrimary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)

            // R4: Only show grading criteria when student explicitly reveals it after attempting recall
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button(action: { teacher.quizWrongQuestion(item) }) {
                        HStack(spacing: 5) {
                            Image(systemName: "mic.badge.plus")
                            Text("🎙 立即语音抽查")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)

                    Button(action: { showCriteria.toggle() }) {
                        HStack(spacing: 4) {
                            Image(systemName: showCriteria ? "eye.slash" : "eye")
                            Text(showCriteria ? "收起采分标准" : "查看采分标准（先口述再核对）")
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .fixedSize()
                        .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button(action: { teacher.dismissWrongQuestion(item) }) {
                        Label("废除考点", systemImage: "trash")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.red)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .fixedSize()
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.redSoft))
                    }
                    .buttonStyle(.plain)
                }
            }

            if showCriteria {
                Text("采分核心线索：\(item.gradingCriteria)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
            }

            if !item.options.isEmpty {
                if showOptionsHint {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("辅助对照选项（建议仅在先口述回忆后核对）")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.textTertiary)
                            Spacer()
                            Button("收起选项") {
                                showOptionsHint = false
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CodexTheme.textSecondary)
                        }
                        ForEach(item.options) { opt in
                            QuizOptionButton(letter: opt.letter, text: opt.text) {
                                teacher.answerWrongQuestion(item, answer: opt.answerValue)
                            }
                        }
                    }
                    .padding(.top, 4)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: hasAttemptedRecall ? "checkmark.shield" : "lock.shield")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(hasAttemptedRecall ? CodexTheme.accent : CodexTheme.amber)
                        Text(hasAttemptedRecall
                             ? "已完成一轮回忆，可按需展开选项提示核对"
                             : "防能力幻觉：辅助选项已折叠，请先点击上方「立即语音抽查」口述回忆")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        Spacer()
                        Button("展开选项提示") {
                            showOptionsHint = true
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(CodexTheme.blueSoft))
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                }
            }
        }
    }
}

/// R5 In-Place Verification Sandbox Card inside `.current` classroom stage:
/// lets the learner submit either a dynamic suggested prediction or their own free-form hypothesis
/// and inspect the simulated causal trace right alongside the main chalkboard (without overwriting it).
struct LiveVerificationSandboxCard: View {
    @ObservedObject var teacher: Teacher
    @State private var customPrediction: String = ""
    @State private var isExpanded: Bool = false

    var body: some View {
        let predictions = teacher.suggestedSandboxPredictions
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(action: { withAnimation(.easeOut(duration: 0.16)) { isExpanded.toggle() } }) {
                    HStack(spacing: 6) {
                        Image(systemName: "flask.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                        Text("R5 先预测再验真")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text(teacher.current.phase)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(CodexTheme.blueSoft))
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CodexTheme.textTertiary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                if let matched = teacher.lastSandboxResult?.predictionMatched {
                    HStack(spacing: 4) {
                        Image(systemName: matched ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(matched ? "预测与实测吻合" : "预测与因果偏差，看下方推演")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(matched ? CodexTheme.accent : CodexTheme.amber)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(matched ? CodexTheme.accentSoft : CodexTheme.amberSoft))
                } else if !isExpanded {
                    Text("点击展开猜想推演")
                        .font(.system(size: 11))
                        .foregroundStyle(CodexTheme.textTertiary)
                }
            }

            if isExpanded {
                Text("不背现成结论：先选一个对比猜想，或自己写一句话预测运行/推演结果，再由状态机或公式实测验证。")
                    .font(.system(size: 12))
                    .foregroundStyle(CodexTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(predictions, id: \.self) { pred in
                            let selected = teacher.lastSandboxPrediction == pred
                            Button(action: {
                                customPrediction = pred
                                teacher.runVerificationSandbox(prediction: pred)
                            }) {
                                HStack(spacing: 5) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "play.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(selected ? CodexTheme.accent : CodexTheme.blue)
                                    Text(pred)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(CodexTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .fixedSize()
                                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? CodexTheme.accentSoft : CodexTheme.surfaceSecondary))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? CodexTheme.accent.opacity(0.6) : CodexTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("或输入你自己的先验预测（回车运行验真）…", text: $customPrediction)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1))
                        .onSubmit {
                            teacher.runVerificationSandbox(prediction: customPrediction)
                        }

                    Button(action: { teacher.runVerificationSandbox(prediction: customPrediction) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle.fill")
                            Text("运行推演")
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)
                    .disabled(customPrediction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let result = teacher.lastSandboxResult {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(result.traceLines.enumerated()), id: \.offset) { idx, line in
                            HStack(alignment: .top, spacing: 8) {
                                Text(String(format: "%2d", idx + 1))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(hex: 0x64748B))
                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(
                                        line.contains("✅") ? Color(hex: 0x34D399) :
                                        (line.contains("⚠️") || line.contains("❌") ? Color(hex: 0xFBBF24) : Color(hex: 0xE2E8F0))
                                    )
                                    .lineSpacing(3)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x0F172A)))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isExpanded ? 14 : 11)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CodexTheme.border, lineWidth: 1))
        .onChange(of: teacher.lastSandboxResult?.traceLines.count ?? 0) { count in
            if count > 0 {
                withAnimation(.easeOut(duration: 0.16)) {
                    isExpanded = true
                }
            }
        }
    }
}



import SwiftUI
import AppKit

// Graph & Markdown views extracted to InteractiveGraphView.swift and MarkdownNotesWorkspaceView.swift

struct MasteryStatPill: View {
    let label: String
    let count: Int
    let color: Color
    let bg: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(label) \(count)")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .fixedSize()
        .background(Capsule().fill(bg))
    }
}

struct MindmapNodeCard: View {
    let node: KnowledgeNode
    let isRoot: Bool
    let isSelected: Bool
    var isRecentlyLit: Bool = false
    let onSelect: () -> Void
    let onSpeak: () -> Void
    let onQuiz: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(badgeColor)
                    .frame(width: 7, height: 7)
                Text(node.mastery.rawValue)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(badgeColor)
                Spacer()
                if isRecentlyLit {
                    Text("✨ 本节新点亮")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CodexTheme.accentSoft))
                } else if isRoot {
                    Text("主干")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(CodexTheme.blue)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CodexTheme.blueSoft))
                }
            }

            Text(node.title)
                .font(.system(size: isRoot ? 14 : 13, weight: .bold))
                .foregroundStyle(CodexTheme.textPrimary)
                .lineLimit(2)

            Text(node.summary)
                .font(.system(size: 11))
                .foregroundStyle(CodexTheme.textSecondary)
                .lineLimit(2)

            if let dueBadge = dueStatusBadge {
                HStack(spacing: 5) {
                    Image(systemName: node.isDueForReview() ? "clock.badge.exclamationmark.fill" : "calendar.badge.clock")
                        .font(.system(size: 10))
                    Text(dueBadge)
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(node.isDueForReview() ? CodexTheme.red : CodexTheme.blue)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(node.isDueForReview() ? CodexTheme.redSoft : CodexTheme.blueSoft))
            }

            if !node.expectedKeywords.isEmpty {
                Text("前置锚点：\(node.expectedKeywords.prefix(3).joined(separator: " · "))")
                    .font(.system(size: 10))
                    .foregroundStyle(CodexTheme.textTertiary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Button(action: onSpeak) {
                    Text("🎧 讲解")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CodexTheme.controlBorder, lineWidth: 1.1))
                }
                .buttonStyle(.plain)

                Button(action: onQuiz) {
                    Text("🎯 抽查")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(CodexTheme.accentSoft))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CodexTheme.accent.opacity(0.55), lineWidth: 1.1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color(hex: 0xECFDF5) : CodexTheme.inputBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? CodexTheme.accent : CodexTheme.controlBorder, lineWidth: isSelected ? 1.8 : 1.2)
        )
        .shadow(color: Color.black.opacity(isSelected ? 0.06 : 0.02), radius: 6, y: 2)
        .onTapGesture { onSelect() }
    }

    private var badgeColor: Color {
        switch node.mastery {
        case .mastered: return CodexTheme.accent
        case .needsReview: return CodexTheme.amber
        case .unlearned: return CodexTheme.textTertiary
        }
    }

    private var dueStatusBadge: String? {
        guard let dueAt = node.dueAt, node.mastery != .unlearned else { return nil }
        let now = Date()
        if dueAt <= now {
            return "今日到期复查 · 间隔 \(max(1, node.reviewIntervalDays)) 天"
        }
        let daysLeft = max(1, Int(ceil(dueAt.timeIntervalSince(now) / 86_400.0)))
        return "\(daysLeft) 天后复查 · 已连续 \(node.reviewStreak) 次"
    }
}

// MARK: - Specialized Module 2: English Vocabulary Test View (单词检测)

struct VocabTestView: View {
    @ObservedObject var teacher: Teacher
    @State private var hideMeanings = false
    @State private var revealedCardIDs: Set<String> = []
    @State private var showBuiltinSample = false

    private var usingBuiltinSample: Bool {
        teacher.materialDerivedVocabCards.isEmpty && showBuiltinSample
    }

    private var cards: [VocabCard] {
        let dynamicCards = teacher.materialDerivedVocabCards
        if !dynamicCards.isEmpty { return dynamicCards }
        return showBuiltinSample ? BuiltInCourses.englishCourse().vocabItems : []
    }

    private var sourceDescription: String {
        if !teacher.currentCourse.vocabItems.isEmpty {
            return "《\(teacher.currentCourse.name)》专项词根与语境单词检测（共 \(cards.count) 词）"
        }
        if !teacher.materialDerivedVocabCards.isEmpty {
            return "已从《\(teacher.currentCourse.name)》导入资料自动抽取 \(cards.count) 个核心词条"
        }
        return usingBuiltinSample ? "四级高频词根示范卡片（预览）" : "《\(teacher.currentCourse.name)》词条与核心术语检测"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sourceDescription)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(CodexTheme.accent)
                        Text("拒绝孤立死背中文词表：每个词条绑定「上下文出处 + 老师语音精讲 + 语音抽查」。点击「语音抽查」后直接开口回答词义或边界。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()
                    if !cards.isEmpty {
                        Button(action: {
                            hideMeanings.toggle()
                            revealedCardIDs = []
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: hideMeanings ? "eye.slash.fill" : "eye.fill")
                                Text(hideMeanings ? "遮挡释义中" : "遮挡释义自测")
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(hideMeanings ? CodexTheme.amber : CodexTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(hideMeanings ? CodexTheme.amberSoft : CodexTheme.controlBg))
                            .overlay(Capsule().stroke(hideMeanings ? CodexTheme.amber.opacity(0.55) : CodexTheme.controlBorder, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if cards.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("本课暂未导入词表或含英文/专业术语的讲义")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("导入 .md / .txt / .pdf 学习资料后，系统会自动抽取核心术语生成可语音抽查的词卡；不会用不相干的课程词库顶包。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        HStack(spacing: 10) {
                            Button("导入本课讲义自动抽词") {
                                teacher.importFiles()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(hex: 0x18181B))

                            Button("体验四级词根示范卡片") {
                                showBuiltinSample = true
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } else if usingBuiltinSample {
                HStack {
                    Text("当前为四级词汇示范预览，不影响《\(teacher.currentCourse.name)》自身课程进度。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                    Spacer()
                    Button("退出示范") { showBuiltinSample = false }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.blue)
                }
            }

            ForEach(cards) { card in
                let isMasked = hideMeanings && !revealedCardIDs.contains(card.id)
                Card {
                    HStack(alignment: .center) {
                        HStack(spacing: 10) {
                            Text(card.word)
                                .font(.system(size: 18, weight: .bold, design: .serif))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Text(card.phonetic)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(CodexTheme.textSecondary)
                            Text(card.pos)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.blue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(CodexTheme.blueSoft))
                        }
                        Spacer()
                        Button(action: { teacher.toggleVocabMastered(card.id) }) {
                            HStack(spacing: 4) {
                                Image(systemName: card.mastered ? "checkmark.circle.fill" : "circle")
                                Text(card.mastered ? "已掌握" : "待巩固")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(card.mastered ? CodexTheme.accent : CodexTheme.amber)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(card.mastered ? CodexTheme.accentSoft : CodexTheme.amberSoft))
                            .overlay(Capsule().stroke((card.mastered ? CodexTheme.accent : CodexTheme.amber).opacity(0.5), lineWidth: 1.1))
                        }
                        .buttonStyle(.plain)
                    }

                    if isMasked {
                        Button(action: { revealedCardIDs.insert(card.id) }) {
                            HStack(spacing: 6) {
                                Image(systemName: "eye")
                                Text("点击显影中文释义与译文（建议先口头造句或点「语音抽查」）")
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.amber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.amberSoft))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.amber.opacity(0.55), lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(card.meaning)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.violet)
                        Text("词根拆解：\(card.rootNote)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(CodexTheme.violet)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.violetSoft))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.exampleEn)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                        if !isMasked {
                            Text(card.exampleZh)
                                .font(.system(size: 12))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }
                    }
                    .padding(.top, 2)

                    HStack(spacing: 10) {
                        Button(action: { teacher.speakVocab(card) }) {
                            Label("🎧 老师发音与词根精讲", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.quizVocab(card) }) {
                            Label("🎯 语音抽查此词", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}

// MARK: - Specialized Module 3: English Reading View (英语文章阅读)

struct EnglishReadingView: View {
    @ObservedObject var teacher: Teacher
    @State private var showBuiltinSample = false

    private var dynamicPassage: EnglishPassage? {
        if let authored = teacher.currentCourse.englishPassage {
            return authored
        }
        let props = teacher.dynamicCoursePropositions
        if !props.isEmpty {
            let paras = props.prefix(4).enumerated().map { idx, item in
                EnglishParagraph(
                    id: "dyn-para-\(idx)",
                    en: item.conclusion,
                    zh: "来源：\(item.sourceLabel) · 前置条件：\(item.prerequisites)",
                    grammarNote: "核心逻辑关键词：\(item.keywords.joined(separator: " / "))。试着用自己的话拆解因果主线。",
                    highlightWords: Array(item.keywords.prefix(3)),
                    explainSpeech: "我们来看《\(teacher.currentCourse.name)》第 \(idx + 1) 段核心命题：\(item.conclusion)。前置条件是 \(item.prerequisites)。",
                    quizPrompt: "合上上面段落，用你自己的话说说第 \(idx + 1) 段的核心逻辑和前提边界？",
                    expectedKeywords: item.keywords
                )
            }
            return EnglishPassage(
                title: "\(teacher.currentCourse.name) · 动态段落精读",
                sourceBadge: teacher.courseMaterials.isEmpty ? "由本课步骤自动编排" : "由导入资料自动分段",
                paragraphs: paras
            )
        }
        return showBuiltinSample ? BuiltInCourses.englishCourse().englishPassage : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let passage = dynamicPassage {
                Card(accent: true) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(passage.title)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Text(passage.sourceBadge)
                                .font(.system(size: 12))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }
                        Spacer()
                        if showBuiltinSample && teacher.currentCourse.englishPassage == nil {
                            Button("退出示范") { showBuiltinSample = false }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                        Button(action: { teacher.bilingualMode.toggle() }) {
                            HStack(spacing: 5) {
                                Image(systemName: "globe")
                                Text(teacher.bilingualMode ? "双语/提示对照" : "纯原文沉浸")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(CodexTheme.blueSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(Array(passage.paragraphs.enumerated()), id: \.element.id) { idx, para in
                Card {
                    LabelView(text: "Paragraph #0\(idx + 1)", badge: "长难句精析", badgeColor: CodexTheme.blue)

                    Text(para.en)
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .lineSpacing(6)
                        .foregroundStyle(CodexTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if teacher.bilingualMode {
                        Text(para.zh)
                            .font(.system(size: 13.5))
                            .lineSpacing(5)
                            .foregroundStyle(CodexTheme.textSecondary)
                            .padding(.top, 2)
                    }

                    HStack(spacing: 6) {
                        Text("核心词组：")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(CodexTheme.textTertiary)
                        ForEach(para.highlightWords, id: \.self) { w in
                            Text(w)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.accentSoft))
                        }
                    }

                    Text(para.grammarNote)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(hex: 0x1E40AF))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.blueSoft))

                    HStack(spacing: 10) {
                        Button(action: { teacher.speakEnglishParagraph(para) }) {
                            Label("🎧 老师带读并拆解本段", systemImage: "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                        }
                        .buttonStyle(.plain)

                        Button(action: { teacher.quizEnglishParagraph(para) }) {
                            Label("🎯 提问本段核心逻辑", systemImage: "mic.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
                }
            } else {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("《\(teacher.currentCourse.name)》暂未加载阅读语料")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("导入外刊或英文讲义后，系统会自动按段拆解长难句并交由老师带读提问。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        HStack(spacing: 10) {
                            Button("导入外刊 / 英文讲义") { teacher.importFiles() }
                                .buttonStyle(.borderedProminent)
                                .tint(Color(hex: 0x18181B))
                            Button("体验经济学人长难句示范") { showBuiltinSample = true }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Specialized Module 4: Music Theory View (乐理学习)

struct MusicTheoryView: View {
    @ObservedObject var teacher: Teacher
    @State private var showBuiltinSample = false
    @State private var dynamicChordName = "Dm7"

    private var theory: MusicTheoryContent? {
        if let authored = teacher.currentCourse.musicTheory {
            return authored
        }
        return showBuiltinSample ? BuiltInCourses.musicCourse().musicTheory : nil
    }

    private let pianoKeys: [(note: String, solfege: String, freq: Double, isBlack: Bool)] = [
        ("C4", "1 Do", 261.63, false),
        ("C#4", "#1", 277.18, true),
        ("D4", "2 Re", 293.66, false),
        ("D#4", "#2", 311.13, true),
        ("E4", "3 Mi", 329.63, false),
        ("F4", "4 Fa", 349.23, false),
        ("F#4", "#4", 369.99, true),
        ("G4", "5 Sol", 392.00, false),
        ("G#4", "#5", 415.30, true),
        ("A4", "6 La", 440.00, false),
        ("A#4", "#6", 466.16, true),
        ("B4", "7 Si", 493.88, false),
        ("C5", "1̇ Do", 523.25, false)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Interactive 13-Key Piano Keyboard
            Card(accent: true) {
                LabelView(text: "互动钢琴与音阶实验室 (24kHz 泛音合成)", badge: "点击琴键即刻发声", badgeColor: CodexTheme.accent)

                Text(theory?.subtitle ?? "《\(teacher.currentCourse.name)》可随时点按钢琴实时试音，或输入任意和弦名实算频点。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pianoKeys, id: \.note) { key in
                            Button(action: {
                                teacher.playPianoPreview(frequencies: [key.freq], duration: 0.9)
                            }) {
                                VStack(spacing: 6) {
                                    Spacer()
                                    Text(key.note)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(key.isBlack ? .white : CodexTheme.textPrimary)
                                    Text(key.solfege)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(key.isBlack ? Color.white.opacity(0.75) : CodexTheme.textSecondary)
                                }
                                .padding(.bottom, 10)
                                .frame(width: key.isBlack ? 44 : 52, height: key.isBlack ? 86 : 112)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(key.isBlack ? Color(hex: 0x18181B) : Color.white)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(CodexTheme.border, lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            // Chord & Interval Cards (dynamic for current course, or interactive chord synthesizer)
            if let theory {
                if showBuiltinSample && teacher.currentCourse.musicTheory == nil {
                    HStack {
                        Text("当前展示内置和弦示范，下方实时和弦演算器依然可用。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        Spacer()
                        Button("收起示范") { showBuiltinSample = false }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                    }
                }
                ForEach(theory.chords) { chord in
                    Card {
                        HStack {
                            Text(chord.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Spacer()
                            Text(chord.colorTag)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.violet)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.violetSoft))
                        }

                        HStack(spacing: 16) {
                            Label("音名：\(chord.notesLabel)", systemImage: "music.note")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.blue)
                            Label("首调简谱：\(chord.jianpu)", systemImage: "number")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.accent)
                        }

                        Text(chord.staffNote)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(CodexTheme.textSecondary)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.surfaceSecondary))

                        HStack(spacing: 10) {
                            Button(action: {
                                teacher.playPianoPreview(frequencies: chord.frequencies, duration: 1.3)
                            }) {
                                Label("🔊 仅弹奏和弦音响", systemImage: "pianokeys")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)

                            Button(action: { teacher.playAndExplainChord(chord) }) {
                                Label("🎧 边弹边听老师讲色彩", systemImage: "speaker.wave.2.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                            }
                            .buttonStyle(.plain)

                            Button(action: { teacher.quizChord(chord) }) {
                                Label("🎯 听音辨和弦抽查", systemImage: "mic.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.accent)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.accent.opacity(0.55), lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                Card {
                    LabelView(text: "《\(teacher.currentCourse.name)》动态十二平均律和弦演算器", badge: "按和弦记号实时演算", badgeColor: CodexTheme.violet)
                    Text("输入任意大三/小三/属七/大七和弦（如 Dm7、Fmaj7、G7、Am、Bb），系统实时算出各音频率并用 24kHz 钢琴合成发声：")
                        .font(.system(size: 12.5))
                        .foregroundStyle(CodexTheme.textSecondary)

                    HStack(spacing: 8) {
                        TextField("输入和弦代号（例：G7 / Fmaj7 / Am）", text: $dynamicChordName)
                            .textFieldStyle(.roundedBorder)
                        Button("🔊 算频并发声检验") {
                            teacher.runVerificationSandbox(prediction: dynamicChordName, customTopic: dynamicChordName)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0x18181B))

                        Button("加载示范和弦库") {
                            showBuiltinSample = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if !teacher.dynamicCoursePropositions.isEmpty {
                    DynamicCoursePropositionLabCard(
                        teacher: teacher,
                        domainBadge: "本课乐理考点",
                        title: "《\(teacher.currentCourse.name)》乐理命题与听辨",
                        subtitle: "已从当前课程步骤与导入乐理材料中自动汇总：",
                        switchToClassicTitle: nil,
                        onSwitchToClassic: nil
                    )
                }
            }
        }
    }
}

// MARK: - Specialized Module 5: Song Practice & Metronome View (歌曲练习)

struct SongPracticeView: View {
    @ObservedObject var teacher: Teacher
    @ObservedObject var synth = MusicSynthPlayer.shared
    @State private var showBuiltinSample = false

    private var song: SongPracticeContent? {
        if let authored = teacher.currentCourse.songPractice {
            return authored
        }
        return showBuiltinSample ? BuiltInCourses.musicCourse().songPractice : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Interactive Metronome Card
            Card(accent: true) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(song?.title ?? "《\(teacher.currentCourse.name)》视唱与节拍练习")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text(song?.keyAndMeter ?? "自由节拍练习 · 60–140 BPM 可调")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()

                    // 4-Beat Visual Indicator
                    HStack(spacing: 8) {
                        ForEach(1...4, id: \.self) { beat in
                            Circle()
                                .fill(synth.isMetronomeRunning && synth.currentBeat == beat
                                      ? (beat == 1 ? CodexTheme.amber : CodexTheme.accent)
                                      : Color(hex: 0xE4E4E7))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Text("\(beat)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(synth.isMetronomeRunning && synth.currentBeat == beat ? .white : CodexTheme.textSecondary)
                                )
                        }
                    }
                }

                HStack(spacing: 14) {
                    Button(action: { teacher.toggleMetronomeSafely() }) {
                        HStack(spacing: 6) {
                            Image(systemName: synth.isMetronomeRunning ? "stop.fill" : "metronome.fill")
                            Text(synth.isMetronomeRunning ? "停止节拍器" : "启动节拍器 (\(Int(synth.bpm)) BPM)")
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(synth.isMetronomeRunning ? CodexTheme.red : Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)

                    Text("BPM 速度：\(Int(synth.bpm))")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .frame(width: 90, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { synth.bpm },
                            set: { synth.updateBPM($0) }
                        ),
                        in: 60...140,
                        step: 2
                    )
                    .frame(width: 180)

                    Spacer()
                }
            }

            // Phrase-by-Phrase Vocal & Solfege Practice (or dynamic course fallback)
            if let song {
                if showBuiltinSample && teacher.currentCourse.songPractice == nil {
                    HStack {
                        Text("当前展示视唱示范曲目，可随时收起回到《\(teacher.currentCourse.name)》。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        Spacer()
                        Button("收起示范") { showBuiltinSample = false }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.blue)
                    }
                }
                ForEach(song.phrases) { phrase in
                    Card {
                        LabelView(text: phrase.barRange, badge: "简谱 + 换气记号 (∨)", badgeColor: CodexTheme.accent)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("简谱：\(phrase.jianpu)")
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(CodexTheme.blue)
                            Text("唱词：\(phrase.lyrics)")
                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CodexTheme.textPrimary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))

                        Text(phrase.breathNote)
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)

                        Text("练习提示：\(phrase.practicePrompt)")
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.blue)

                        HStack(spacing: 10) {
                            Button(action: {
                                let notes = phrase.melody.map { ($0.freq, $0.duration) }
                                teacher.playMelodyPreview(notes: notes)
                            }) {
                                Label("🎵 播放本句示范旋律", systemImage: "play.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.controlBorder, lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)

                            Button(action: { teacher.coachSongPhrase(phrase) }) {
                                Label("🎤 老师示范讲唱法并听我跟练", systemImage: "mic.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x18181B)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("《\(teacher.currentCourse.name)》暂未配置分段曲谱")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("可使用上方实时节拍器跟随《\(teacher.currentCourse.name)》的节奏与旋律要点口头演练，或展开示范曲目练耳。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        Button("加载视唱练耳示范曲目") { showBuiltinSample = true }
                            .buttonStyle(.bordered)
                    }
                }
                if !teacher.dynamicCoursePropositions.isEmpty {
                    DynamicCoursePropositionLabCard(
                        teacher: teacher,
                        domainBadge: "本课演唱/节奏要点",
                        title: "《\(teacher.currentCourse.name)》动态演练段落",
                        subtitle: "点击「口头演练」可配合上方节拍器向老师逐段讲解：",
                        switchToClassicTitle: nil,
                        onSwitchToClassic: nil
                    )
                }
            }
        }
        .onAppear {
            if !synth.isMetronomeRunning {
                synth.updateBPM(Double(song?.defaultBPM ?? 88))
            }
        }
    }
}

// MARK: - Shared Dynamic Course Proposition Lab (binds to current course steps & imported materials)

struct DynamicCoursePropositionLabCard: View {
    @ObservedObject var teacher: Teacher
    let domainBadge: String
    let title: String
    let subtitle: String
    let switchToClassicTitle: String?
    let onSwitchToClassic: (() -> Void)?

    @State private var revealedIDs: Set<String> = []
    @State private var whatIfPrediction: String = ""

    var body: some View {
        let items = teacher.dynamicCoursePropositions
        VStack(alignment: .leading, spacing: 14) {
            Card(accent: true) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        LabelView(text: title, badge: domainBadge, badgeColor: CodexTheme.blue)
                        Text(subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                    }
                    Spacer()
                    if let switchToClassicTitle, let onSwitchToClassic {
                        Button(switchToClassicTitle, action: onSwitchToClassic)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }

            if items.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("《\(teacher.currentCourse.name)》暂无可拆解的讲义命题")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        Text("请先导入本课讲义（.md / .txt / .pdf）或开启课堂步骤，实验台会自动抽出核心公式、要件与因果命题供推演。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(CodexTheme.textSecondary)
                        Button("导入本课学习资料") { teacher.importFiles() }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(hex: 0x18181B))
                    }
                }
            } else {
                ForEach(items) { item in
                    let isRevealed = revealedIDs.contains(item.id)
                    Card {
                        HStack {
                            Text(item.title)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Spacer()
                            Text(item.sourceLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(CodexTheme.violet)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(CodexTheme.violetSoft))
                        }

                        if !item.prerequisites.isEmpty {
                            Text("前置条件：\(item.prerequisites)")
                                .font(.system(size: 12))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }

                        if !item.keywords.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(item.keywords.prefix(4), id: \.self) { kw in
                                    Text(kw)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.accent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(CodexTheme.accentSoft))
                                }
                            }
                        }

                        Button(action: {
                            if isRevealed { revealedIDs.remove(item.id) } else { revealedIDs.insert(item.id) }
                        }) {
                            Text(isRevealed ? "✅ 核对结论：\(item.conclusion)" : "🔒 先自己口头推一遍条件，再点击核对本条结论")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isRevealed ? CodexTheme.textPrimary : CodexTheme.blue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 7).fill(isRevealed ? CodexTheme.controlBg : CodexTheme.blueSoft))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke((isRevealed ? CodexTheme.controlBorder : CodexTheme.blue.opacity(0.45)), lineWidth: 1.1))
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            Button("🎧 让老师拆解这一命题") {
                                teacher.explainLabConcept(
                                    topic: item.title,
                                    speech: "围绕《\(teacher.currentCourse.name)》的「\(item.title)」：我们先确认前置条件——\(item.prerequisites)。记住核心关键词 \(item.keywords.joined(separator: "、"))，试着自己推下一步。",
                                    board: [
                                        "🔬 动态实验推演 · \(item.title)",
                                        "前置：\(item.prerequisites)",
                                        "关键锚点：\(item.keywords.joined(separator: "、"))",
                                        "结论：\(item.conclusion)"
                                    ]
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(hex: 0x18181B))

                            Button("🎙 递交老师口头演练") {
                                teacher.startLabSocraticQuiz(
                                    prompt: "关于「\(item.title)」，如果不直接背结论，你能说出它成立的前提条件，以及去掉条件后会怎么错吗？",
                                    expectedKeywords: item.keywords,
                                    rightResponse: "推得很稳！「\(item.title)」的前提条件与因果链条已经完全扣紧了。",
                                    wrongResponse: "提示：顺着「\(item.keywords.first ?? item.title)」的成立前提，试着反过来举一个不成立的反例。",
                                    sampleAnswers: ["必须先满足 \(item.keywords.joined(separator: "、")) 才能得出结论"],
                                    board: [
                                        "🎙 实验命题抽查 · \(item.title)",
                                        "前提条件：\(item.prerequisites)"
                                    ]
                                )
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Card {
                    LabelView(text: "What-If 条件反转验真", badge: "提交给老师验真", badgeColor: CodexTheme.accent)
                    HStack(spacing: 8) {
                        TextField("输入条件变化猜想（例：如果去掉前置条件…）", text: $whatIfPrediction)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                teacher.runVerificationSandbox(prediction: whatIfPrediction)
                            }
                        Button("推演验证") {
                            teacher.runVerificationSandbox(prediction: whatIfPrediction)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(CodexTheme.accent)
                        .disabled(whatIfPrediction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let result = teacher.lastSandboxResult {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(result.traceLines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(CodexTheme.textPrimary)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                    }
                }
            }
        }
    }
}

// MARK: - Specialized Module 6–10: STEM, Law, Art, Geo/History & Chinese Labs

struct FormulaLabView: View {
    @ObservedObject var teacher: Teacher
    @State private var x0: Double = 0.0
    @State private var modeIndex: Int = 0
    @State private var revealStep2 = false
    @State private var revealStep3 = false
    @State private var forceClassicDemo = false

    private var useClassicCalculus: Bool {
        forceClassicDemo || teacher.matchesClassicScenario(
            courseIDs: ["science-calculus"],
            keywords: ["导数", "极值", "拐点", "x³", "x^3", "微积分"]
        )
    }

    private var yVal: Double {
        modeIndex == 0 ? pow(x0, 3) : (pow(x0, 3) - 3 * x0)
    }
    private var slopeVal: Double {
        modeIndex == 0 ? (3 * pow(x0, 2)) : (3 * pow(x0, 2) - 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !useClassicCalculus {
                DynamicCoursePropositionLabCard(
                    teacher: teacher,
                    domainBadge: "公式与因果推导",
                    title: "《\(teacher.currentCourse.name)》动态公式与定律推演台",
                    subtitle: "已按当前课程步骤与导入讲义提取核心命题与公式前提（不再硬编码微积分案例）：",
                    switchToClassicTitle: "查看微积分切线示范",
                    onSwitchToClassic: { forceClassicDemo = true }
                )
            } else {
                Card(accent: true) {
                    HStack {
                        LabelView(text: "数理化公式推导与动态函数实验台", badge: "互动可视化 + 遮挡推导", badgeColor: CodexTheme.blue)
                        Spacer()
                        if forceClassicDemo {
                            Button("切回本课动态命题") { forceClassicDemo = false }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }

                Picker("模型", selection: $modeIndex) {
                    Text("反例：f(x) = x³ (拐点非极值)").tag(0)
                    Text("双极值：f(x) = x³ - 3x").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                HStack(spacing: 16) {
                    Text(String(format: "切点 x₀ = %.2f", x0))
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .fixedSize()
                    Slider(value: $x0, in: -1.8...1.8, step: 0.05)
                    Text(String(format: "f(x₀) = %.2f · 切线斜率 f'(x₀) = %.2f", yVal, slopeVal))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(abs(slopeVal) < 0.08 ? CodexTheme.amber : CodexTheme.accent)
                        .lineLimit(1)
                        .fixedSize()
                }

                Canvas { ctx, size in
                    let midX = size.width / 2
                    let midY = size.height / 2
                    let scaleX = size.width / 4.4
                    let scaleY = size.height / 8.0

                    var axes = Path()
                    axes.move(to: CGPoint(x: 0, y: midY))
                    axes.addLine(to: CGPoint(x: size.width, y: midY))
                    axes.move(to: CGPoint(x: midX, y: 0))
                    axes.addLine(to: CGPoint(x: midX, y: size.height))
                    ctx.stroke(axes, with: .color(Color(hex: 0xD4D4D8)), lineWidth: 1)

                    var curve = Path()
                    var first = true
                    var x = -2.0
                    while x <= 2.0 {
                        let y = modeIndex == 0 ? pow(x, 3) : (pow(x, 3) - 3 * x)
                        let pt = CGPoint(x: midX + x * scaleX, y: midY - y * scaleY)
                        if first { curve.move(to: pt); first = false } else { curve.addLine(to: pt) }
                        x += 0.04
                    }
                    ctx.stroke(curve, with: .color(CodexTheme.blue), lineWidth: 2.5)

                    let px = midX + x0 * scaleX
                    let py = midY - yVal * scaleY
                    var tangent = Path()
                    let dx = 0.9
                    tangent.move(to: CGPoint(x: px - dx * scaleX, y: py + slopeVal * dx * scaleY))
                    tangent.addLine(to: CGPoint(x: px + dx * scaleX, y: py - slopeVal * dx * scaleY))
                    ctx.stroke(tangent, with: .color(CodexTheme.amber), lineWidth: 2)
                    ctx.fill(Path(ellipseIn: CGRect(x: px - 5, y: py - 5, width: 10, height: 10)), with: .color(CodexTheme.accent))
                }
                .frame(height: 180)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0xFAFAFA)))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(CodexTheme.border, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Button("🎧 让老师结合当前切点位置精讲") {
                            let msg = modeIndex == 0
                                ? "你看当前切点 x0 在 \(String(format: "%.1f", x0))，当滑到 0 时斜率确实变成 0 了，但往左往右移一点点，斜率依然是正数，没有变号，所以它是水平拐点而不是极值点！"
                                : "在 f(x)=x³-3x 中，x=-1 和 x=1 两侧斜率发生了正负翻转，这才是真正的极大值点和极小值点。"
                            let modelName = modeIndex == 0 ? "f(x) = x³" : "f(x) = x³ - 3x"
                            teacher.explainLabConcept(
                                topic: "切点导数精讲",
                                speech: msg,
                                board: [
                                    "📐 公式实验台 · \(modelName)",
                                    String(format: "当前切点 x₀ = %.2f | f(x₀) = %.2f", x0, yVal),
                                    String(format: "切线斜率 f'(x₀) = %.2f", slopeVal)
                                ]
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0x18181B))
                        .fixedSize()

                        Button("🎙 语音预测下一步推导") {
                            let modelTopic = modeIndex == 0 ? "f(x)=x^3 水平拐点" : "f(x)=x^3-3x 双极值"
                            teacher.startLabSocraticQuiz(
                                prompt: modeIndex == 0
                                    ? "先别点开步骤 2！预测一下：x=0 左右两侧切线斜率分别是什么符号？"
                                    : "先别点开步骤 2！预测一下：在 (-∞,-1) 和 (-1,1) 区间上，一阶导数符号会怎样变化？",
                                expectedKeywords: modeIndex == 0 ? ["正", "同号", "没有变号", "拐点"] : ["正", "负", "变号", "异号"],
                                rightResponse: "预测很准！现在可以点开下方步骤 2、3 核对符号表了。",
                                wrongResponse: "拖动切点滑块到目标点左、右各停一下，看看 f'(x₀) 的正负号有没有翻转。",
                                sampleAnswers: [modeIndex == 0 ? "左右两侧切线斜率都是正数，同号没有变号" : "x=-1 左侧导数为正，右侧为负"],
                                board: ["📐 先预测再验真 · \(modelTopic)", String(format: "当前切点 x₀ = %.2f · f'(x₀) = %.2f", x0, slopeVal)]
                            )
                        }
                        .buttonStyle(.bordered)
                        .fixedSize()

                        Button("🎯 语音判别当前点") {
                            let isInflectionModel = modeIndex == 0
                            teacher.startLabSocraticQuiz(
                                prompt: isInflectionModel
                                    ? "盯着画布上的 x³ 曲线回答我：在 x=0 处斜率为 0，为什么它不是极值点？"
                                    : "盯着画布上的 x³-3x 回答我：为什么 x=-1 是极大值点而 x=1 是极小值点？",
                                expectedKeywords: isInflectionModel ? ["变号", "同号", "拐点", "递增"] : ["正变负", "负变正", "变号", "斜率"],
                                rightResponse: "推导完全过关！极值点判断的核心永远是导数左右是否异号变号，不是单纯看导数等于零。",
                                wrongResponse: "把视线移到切点左右两侧：看看切线斜率是从正变负、还是两边全正。",
                                sampleAnswers: [isInflectionModel ? "左右两侧导数全为正没有变号，所以只是水平拐点" : "x=-1 左侧斜率为正右侧为负发生变号"],
                                board: ["📐 公式实验台语音抽查", isInflectionModel ? "模型：f(x)=x³ · x₀=\(String(format: "%.2f", x0))" : "模型：f(x)=x³-3x · x₀=\(String(format: "%.2f", x0))"]
                            )
                        }
                        .buttonStyle(.bordered)
                        .fixedSize()
                    }
                }
            }

            Card {
                LabelView(text: "遮挡式分步公式推导（先开口预测下一步，再点击揭晓）", badge: "防抄答案幻觉", badgeColor: CodexTheme.accent)
                VStack(alignment: .leading, spacing: 8) {
                    let isInflection = modeIndex == 0
                    Text(
                        isInflection
                        ? "步骤 1：求一阶导数 f'(x) = 3x²，令 f'(x) = 0 得唯一驻点 x₀ = 0"
                        : "步骤 1：求一阶导数 f'(x) = 3x² - 3 = 3(x + 1)(x - 1)，令 f'(x) = 0 得驻点 x₁ = -1, x₂ = 1"
                    )
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Button(action: { revealStep2.toggle() }) {
                        let step2RevealedText = isInflection
                            ? "✅ 步骤 2：列表判别左右符号 — 在 (-∞,0) 上 f'>0，在 (0,+∞) 上 f'>0，左右同号未发生变号"
                            : "✅ 步骤 2：列表判别左右符号 — 在 (-∞,-1) 上 f'>0，在 (-1,1) 上 f'<0，符号由正变负"
                        let step2LockedText = isInflection
                            ? "🔒 点击揭晓步骤 2（请先用语音说出 x=0 左右两侧导数符号是否变号）"
                            : "🔒 点击揭晓步骤 2（请先用语音说出 x=-1 左右两侧导数符号如何变化）"
                        Text(revealStep2 ? step2RevealedText : step2LockedText)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(revealStep2 ? CodexTheme.textPrimary : CodexTheme.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7).fill(revealStep2 ? CodexTheme.controlBg : CodexTheme.blueSoft))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(revealStep2 ? CodexTheme.controlBorder : CodexTheme.blue.opacity(0.5), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    Button(action: { revealStep3.toggle() }) {
                        let step3RevealedText = isInflection
                            ? "✅ 步骤 3：结论 — x = 0 导数为零但左右不变号，是水平拐点而非极值点"
                            : "✅ 步骤 3：结论 — x = -1 为极大值点 f(-1)=2；x = 1 为极小值点 f(1)=-2"
                        let step3LockedText = isInflection
                            ? "🔒 点击揭晓步骤 3（水平拐点最终结论）"
                            : "🔒 点击揭晓步骤 3（极值点最终结论）"
                        Text(revealStep3 ? step3RevealedText : step3LockedText)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(revealStep3 ? CodexTheme.accent : CodexTheme.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7).fill(revealStep3 ? CodexTheme.accentSoft : CodexTheme.blueSoft))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke((revealStep3 ? CodexTheme.accent : CodexTheme.blue).opacity(0.5), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                }
            }
            }
        }
        .onChange(of: modeIndex) { _ in
            revealStep2 = false
            revealStep3 = false
        }
    }
}

struct LawLabView: View {
    @ObservedObject var teacher: Teacher
    @State private var goodFaith = true
    @State private var fairPrice = true
    @State private var delivered = true
    @State private var forceClassicDemo = false

    private var useClassicCivilLaw: Bool {
        forceClassicDemo || teacher.matchesClassicScenario(
            courseIDs: ["humanities-history-law"],
            keywords: ["民法典", "311", "善意取得", "无权处分"]
        )
    }

    private var verdictPass: Bool { goodFaith && fairPrice && delivered }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !useClassicCivilLaw {
                DynamicCoursePropositionLabCard(
                    teacher: teacher,
                    domainBadge: "要件与反例推演",
                    title: "《\(teacher.currentCourse.name)》构成要件与逻辑校验台",
                    subtitle: "已绑定当前课程讲义要件，可自由测试缺失前提时的结论反转：",
                    switchToClassicTitle: "体验民法典311条示范",
                    onSwitchToClassic: { forceClassicDemo = true }
                )
            } else {
            Card(accent: true) {
                HStack {
                    LabelView(text: "《民法典》第 311 条 · 法定要件证据链与案情反转推演台", badge: "What-If 庭审沙盘", badgeColor: CodexTheme.blue)
                    Spacer()
                    if forceClassicDemo {
                        Button("切回本课动态要件") { forceClassicDemo = false }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                Text("自由拨动下方三个案件事实开关，实时观察法院判决结果如何反转，并听老师按要件拆解：")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                Toggle("要件 ① 受让人受让时为善意（不知无权处分且无重大过失）", isOn: $goodFaith)
                Toggle("要件 ② 以合理市场价格有偿转让（非无偿赠与、非显失公平贱卖）", isOn: $fairPrice)
                Toggle("要件 ③ 动产已完成现实交付（非占有改定）/ 不动产已完成登记", isOn: $delivered)

                VStack(alignment: .leading, spacing: 10) {
                    Text(verdictPass ? "⚖️ 实时裁判结论：三要件齐备，买受人依法善意取得所有权，原权利人仅可向无权处分人索赔。" : "⚠️ 实时裁判结论：构成要件缺失，不成立善意取得！原所有权人有权直接请求返还原物。")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(verdictPass ? CodexTheme.accent : CodexTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("🎧 让老师点评当前案情组合") {
                            let speech = verdictPass
                                ? "当前三个要件全部齐备：善意不知情、合理市价、且完成了现实交付，买受人稳稳取得所有权。"
                                : "注意！你刚刚把其中一个法定要件关掉了。只要善意、合理价格、现实交付三者缺任何一个，善意取得立刻不成立，原物主就能把东西追回来！"
                            teacher.explainLabConcept(
                                topic: "民法典第311条要件点评",
                                speech: speech,
                                board: [
                                    "⚖️ 民法典第 311 条善意取得推演",
                                    "善意：\(goodFaith ? "✅" : "❌") | 合理价格：\(fairPrice ? "✅" : "❌") | 交付/登记：\(delivered ? "✅" : "❌")",
                                    verdictPass ? "结论：成立善意取得" : "结论：不成立善意取得，原权利人可请求返还"
                                ]
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0x18181B))

                        Button("🎙 律师语音质证") {
                            let missingPart = !goodFaith ? "受让人善意" : (!fairPrice ? "合理价格有偿转让" : (!delivered ? "现实交付或登记" : "三要件全部满足"))
                            teacher.startLabSocraticQuiz(
                                prompt: verdictPass
                                    ? "如果我是原物主的代理律师，想推翻这笔善意取得，我该从哪三项条件挑毛病？"
                                    : "现在沙盘已经亮红灯了（缺失：\(missingPart)），你扮演法官，用一句话判给谁以及理由是什么？",
                                expectedKeywords: verdictPass ? ["善意", "合理价格", "交付"] : ["返还", "原所有权人", "缺少", missingPart],
                                rightResponse: "庭审口径非常精准！法律思维就是要按构成要件逐条锁死证据链。",
                                wrongResponse: "提示：严格对照屏幕上亮起的三项法定要件，缺一项就不成立善意取得、原权利人可请求返还原物。",
                                sampleAnswers: [verdictPass ? "挑出受让人非善意、价格不合理或未交付任一漏洞" : "因缺少\(missingPart)不成立善意取得，应返还原物"],
                                board: ["⚖️ 民法典第 311 条庭审质证", verdictPass ? "当前开关：三要件齐备" : "当前缺失：\(missingPart)"]
                            )
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(verdictPass ? CodexTheme.accentSoft : CodexTheme.amberSoft))
            }
            }
        }
    }
}

struct ArtLabView: View {
    @ObservedObject var teacher: Teacher
    @State private var showGoldenGrid = true
    @State private var showPerspective = true
    @State private var warmth: Double = 0.65
    @State private var forceClassicDemo = false

    private var useClassicMonet: Bool {
        forceClassicDemo || teacher.matchesClassicScenario(
            courseIDs: ["art-history"],
            keywords: ["莫奈", "印象派", "日出", "黄金分割", "冷暖"]
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !useClassicMonet {
                DynamicCoursePropositionLabCard(
                    teacher: teacher,
                    domainBadge: "艺术与视觉命题",
                    title: "《\(teacher.currentCourse.name)》构图与技法推演台",
                    subtitle: "已绑定当前课程与导入资料的视觉命题（支持随时对比示范画布）：",
                    switchToClassicTitle: "查看莫奈冷暖实验画布",
                    onSwitchToClassic: { forceClassicDemo = true }
                )
            } else {
            Card(accent: true) {
                HStack {
                    LabelView(text: "美术鉴赏与视觉设计 · 构图辅助线与印象派冷暖并置实验台", badge: "艺术专项", badgeColor: CodexTheme.blue)
                    Spacer()
                    if forceClassicDemo {
                        Button("切回本课命题") { forceClassicDemo = false }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                HStack(spacing: 16) {
                    Toggle("三分法与黄金分割线", isOn: $showGoldenGrid)
                    Toggle("达芬奇焦点透视灭点线", isOn: $showPerspective)
                    HStack(spacing: 6) {
                        Text("光影冷暖对比")
                            .font(.system(size: 12))
                        Slider(value: $warmth, in: 0...1)
                            .frame(width: 140)
                    }
                }

                Canvas { ctx, size in
                    let skyRect = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                    ctx.fill(Path(skyRect), with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.16 + warmth * 0.25, green: 0.24, blue: 0.48 - warmth * 0.15),
                            Color(red: 0.85, green: 0.45 + warmth * 0.2, blue: 0.25)
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: size.height)
                    ))
                    let sunX = size.width * 0.618
                    let sunY = size.height * 0.382
                    ctx.fill(Path(ellipseIn: CGRect(x: sunX - 22, y: sunY - 22, width: 44, height: 44)), with: .color(Color(red: 1.0, green: 0.48, blue: 0.15)))

                    if showGoldenGrid {
                        var g = Path()
                        for r in [0.382, 0.618] {
                            g.move(to: CGPoint(x: size.width * r, y: 0))
                            g.addLine(to: CGPoint(x: size.width * r, y: size.height))
                            g.move(to: CGPoint(x: 0, y: size.height * r))
                            g.addLine(to: CGPoint(x: size.width, y: size.height * r))
                        }
                        ctx.stroke(g, with: .color(.white.opacity(0.65)), lineWidth: 1)
                    }
                    if showPerspective {
                        var p = Path()
                        let vp = CGPoint(x: sunX, y: sunY)
                        for x in stride(from: 0.0, through: size.width, by: size.width / 4) {
                            p.move(to: vp); p.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        ctx.stroke(p, with: .color(Color.yellow.opacity(0.55)), lineWidth: 1)
                    }
                }
                .frame(height: 175)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 10) {
                    Button("🎧 听老师拆解莫奈《日出·印象》冷暖并置与黄金分割") {
                        teacher.explainLabConcept(
                            topic: "印象派构图与色彩",
                            speech: "你看画布右上 0.618 黄金分割焦点处那轮橙红朝阳：莫奈把它的黑白明度做得和周围蓝灰晨雾几乎一样，全靠冷暖互补色并置，让太阳在视网膜上产生轻微颤动的呼吸感。",
                            board: [
                                "🎨 构图与色温实验台",
                                "黄金分割焦点：0.618 × 0.382",
                                "光影冷暖对比度：\(Int(warmth * 100))%（近等明度冷暖并置）"
                            ]
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))

                    Button("🎙 语音赏析抽查") {
                        teacher.startLabSocraticQuiz(
                            prompt: "试着看画布回答：如果把这幅画转成黑白照片，太阳反而不明显，那莫奈是用什么让太阳产生震颤呼吸感的？",
                            expectedKeywords: ["冷暖", "色温", "互补", "明度"],
                            rightResponse: "艺术感知力真强！等明度条件下的冷暖互补并置，正是印象派光学颤动感的秘密。",
                            wrongResponse: "想想看不是黑白明度拉开了太阳，而是靠冷与暖哪两个属性并置对比？",
                            sampleAnswers: ["在近等明度下通过橙暖色和蓝灰冷色冷暖对比并置"],
                            board: ["🎨 印象派视觉原理抽查", "当前色温对比度：\(Int(warmth * 100))%"]
                        )
                    }
                    .buttonStyle(.bordered)
                }
            }
            }
        }
    }
}

struct GeoLabView: View {
    @ObservedObject var teacher: Teacher
    @State private var season: Double = 1.0 // 0=春分, 1=夏至, 2=秋分, 3=冬至
    @State private var forceClassicDemo = false

    private var useClassicMonsoon: Bool {
        forceClassicDemo || teacher.matchesClassicScenario(
            courseIDs: ["humanities-history-law"],
            keywords: ["季风", "气压带", "信风", "夏至", "冬至", "地理"]
        )
    }

    private var seasonSummary: String {
        switch Int(season.rounded()) {
        case 0:
            return "🌱 春分：直射赤道 · 气压带风带居于南北对称中位"
        case 1:
            return "☀️ 夏至：直射北回归线 · 东南信风越赤道右偏成西南季风"
        case 2:
            return "🍂 秋分：直射赤道 · 副高开始南撤，夏季风逐步退场"
        default:
            return "❄️ 冬至：直射南回归线 · 蒙古西伯利亚高压强盛，吹偏北冬季风"
        }
    }

    private var seasonSpeech: String {
        switch Int(season.rounded()) {
        case 0:
            return "当滑块在春分，太阳直射赤道，全球气压带风带处于对称平衡位置，正是由冬向夏过渡的临界点。"
        case 1:
            return "当滑块停在夏至时，太阳直射点北移，南半球的东南信风跨过赤道，受北半球向右的地转偏向力一拐弯，就形成了南亚强劲的西南季风。这道题高考必考两大成因：气压带风带季节移动加上海陆热力性质差异！"
        case 2:
            return "到了秋分，太阳直射点回到赤道，副热带高压南移，海陆热力对比逆转，东亚和南亚夏季风开始减弱撤退。"
        default:
            return "滑到冬至时，太阳直射南回归线，亚欧大陆冷成极强的高压中心，气压梯度从陆地指向海洋，东亚盛行西北风、南亚盛行东北风。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !useClassicMonsoon {
                DynamicCoursePropositionLabCard(
                    teacher: teacher,
                    domainBadge: "时空因果推演",
                    title: "《\(teacher.currentCourse.name)》时空与因果演变推演台",
                    subtitle: "已按当前课程与导入资料提取时空节点与演变条件：",
                    switchToClassicTitle: "查看季风沙盘示范",
                    onSwitchToClassic: { forceClassicDemo = true }
                )
            } else {
            Card(accent: true) {
                HStack {
                    LabelView(text: "地理与历史时空沙盘 · 气压带风带移动与季风成因动态推演", badge: "文综/地理专项", badgeColor: CodexTheme.accent)
                    Spacer()
                    if forceClassicDemo {
                        Button("切回本课命题") { forceClassicDemo = false }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text("季节滑块（0春分 / 1夏至 / 2秋分 / 3冬至）：")
                            .font(.system(size: 12, weight: .semibold))
                            .fixedSize()
                        Slider(value: $season, in: 0...3, step: 1)
                            .frame(maxWidth: 260)
                    }
                    Text(seasonSummary)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(CodexTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accentSoft.opacity(0.65)))
                }

                HStack(spacing: 10) {
                    Button("🎧 让老师按当前季节推演东亚与南亚季风采分点") {
                        teacher.explainLabConcept(
                            topic: "季节与季风推演",
                            speech: seasonSpeech,
                            board: [
                                "🌍 地理时空沙盘推演",
                                seasonSummary,
                                "核心采分点：气压带风带移动 + 海陆热力差异 + 地转偏向力"
                            ]
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))

                    Button("🎙 季风成因口头作答") {
                        teacher.startLabSocraticQuiz(
                            prompt: "考考你地理大题核心采分点：南亚夏季的西南季风是怎么吹出来的？必须说出两个因果词！",
                            expectedKeywords: ["气压带", "风带", "地转偏向", "信风"],
                            rightResponse: "一分不丢！南半球东南信风越过赤道受地转偏向力右偏成西南季风，这就是标准答案！",
                            wrongResponse: "提示：一个词和「太阳直射点带动的气压带风带移动」有关，另一个词和「越过赤道右偏的力」有关。",
                            sampleAnswers: ["气压带风带季节移动，南半球东南信风越赤道受地转偏向力右偏成西南季风"],
                            board: ["🌍 地理沙盘口头抽查", seasonSummary]
                        )
                    }
                    .buttonStyle(.bordered)
                }
            }
            }
        }
    }
}

struct ChineseLabView: View {
    @ObservedObject var teacher: Teacher
    @State private var forceClassicDemo = false

    private var useClassicChinese: Bool {
        forceClassicDemo || teacher.matchesClassicScenario(
            courseIDs: ["humanities-history-law"],
            keywords: ["议论文", "思辨", "修辞", "一类文", "作文"]
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !useClassicChinese {
                DynamicCoursePropositionLabCard(
                    teacher: teacher,
                    domainBadge: "文本意象与思辨",
                    title: "《\(teacher.currentCourse.name)》核心意象与表达推演坊",
                    subtitle: "已从当前课程步骤与导入讲义提取文本命题，支持对比练说与反例检验：",
                    switchToClassicTitle: "查看议论文升格示范",
                    onSwitchToClassic: { forceClassicDemo = true }
                )
            } else {
            Card(accent: true) {
                HStack {
                    LabelView(text: "古诗文意象解码与高考议论文思辨升格工坊", badge: "语文专项", badgeColor: CodexTheme.amber)
                    Spacer()
                    if forceClassicDemo {
                        Button("切回本课命题") { forceClassicDemo = false }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                Text("点击古诗词高频意象卡片或对比下方「套话原句 vs 一类文因果升格句」，听老师逐句批改：")
                    .font(.system(size: 12.5))
                    .foregroundStyle(CodexTheme.textSecondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("❌ 平庸套话原句：青年人只要坚持不懈努力奋斗，就一定能实现人生价值。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                    Text("✅ 一类文思辨升格：脱离时代坐标的盲目苦干往往陷入低水平重复；唯有将个人禀赋嵌入社会真实痛点，努力才能从「自我感动」升华为「价值创造」。")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))

                HStack(spacing: 10) {
                    Button("🎧 听老师拆解为什么升格句能多拿 8 分") {
                        teacher.explainLabConcept(
                            topic: "议论文思辨升格",
                            speech: "你看原句只是喊口号，没有任何因果拆解；升格句先用「脱离时代坐标」划定反面边界，再点出「把个人禀赋嵌入真实痛点」这一转化条件，立刻有了思辨纵深。",
                            board: [
                                "✍️ 议论文思辨升格拆解",
                                "套话病灶：只喊口号、缺少限定边界",
                                "一类文公式：反面边界（脱离…）+ 转化条件（唯有…才能…）"
                            ]
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))

                    Button("🎙 我来说一句思辨升格") {
                        teacher.startLabSocraticQuiz(
                            prompt: "现在换你来练一句议论文升格：试着围绕「慢下来」或「个人奋斗」，加一个反面边界或转化条件说给我听。",
                            expectedKeywords: ["唯有", "边界", "脱离", "并非", "而是", "转化", "盲目"],
                            rightResponse: "好一句一类文思辨句！有了边界限定和转化条件，论点立刻立住了。",
                            wrongResponse: "提示：套用「脱离……的……往往……；唯有……才能……」这个因果条件句式再口头造一句试试。",
                            sampleAnswers: ["脱离目标方向的盲目快跑只是内耗，唯有把定力嵌入长期主义才能走远"],
                            board: ["✍️ 议论文思辨升格演练", "句式脚手架：先划反面边界，再给转化条件"]
                        )
                    }
                    .buttonStyle(.bordered)
                }
            }
            }
        }
    }
}


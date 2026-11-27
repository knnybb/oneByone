import SwiftUI
import AppKit

// MARK: - Bottom Voice-First Immersive Reply Bar

struct CourseMaterialSetupSheet: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPackID: String = ""

    private var packs: [PreparedMaterialPack] {
        let primary = PreparedMaterialLibrary.packs(for: teacher.currentCourse.category)
        return primary.isEmpty ? Array(PreparedMaterialLibrary.all.prefix(6)) : primary
    }

    private var selectedPack: PreparedMaterialPack? {
        packs.first { $0.id == selectedPackID } ?? packs.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("为《\(teacher.currentCourse.name)》选一份学习资料")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("切换未学过的学科不会自动开课：先选预备资料或导入讲义，再决定从第几章第几节开始。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                if teacher.isCourseReady {
                    Button("关闭") { dismiss() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("① 选择预备资料包")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(packs) { pack in
                            let selected = (selectedPack?.id ?? packs.first?.id) == pack.id
                            Button(action: { selectedPackID = pack.id }) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(pack.badge)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(selected ? .white : CodexTheme.accent)
                                        Spacer()
                                        Text("\(pack.chapters.count) 章")
                                            .font(.system(size: 10))
                                            .foregroundStyle(selected ? .white.opacity(0.8) : CodexTheme.textSecondary)
                                    }
                                    Text(pack.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(selected ? .white : CodexTheme.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(pack.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(selected ? .white.opacity(0.85) : CodexTheme.textSecondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).fill(selected ? CodexTheme.accent : Color.white))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? CodexTheme.accent : CodexTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let pack = selectedPack {
                        Text("② 章节预览 · \(pack.title)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(CodexTheme.textPrimary)

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(pack.chapters.enumerated()), id: \.element.id) { idx, chapter in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("第 \(idx + 1) 章 · \(chapter.title)")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Text(chapter.sections.map { "· \($0)" }.joined(separator: "  "))
                                        .font(.system(size: 11))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                        .lineLimit(2)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.surfaceSecondary))
                            }
                        }
                    }

                }
                .padding(20)
            }

            Divider()

            HStack(spacing: 10) {
                Button(action: {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        teacher.importFiles()
                    }
                }) {
                    Label("导入本地 / PDF", systemImage: "folder.badge.plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.controlBorder, lineWidth: 1.25))
                }
                .buttonStyle(.plain)

                Spacer()

                if let pack = selectedPack {
                    Button(action: {
                        teacher.addPreparedMaterial(pack)
                        teacher.chooseStartFromBeginning()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            teacher.activeModule = .files
                            teacher.toast("资料已装载 · 现在可选任意章/节起点")
                        }
                    }) {
                        Text("选用后选章节 →")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.accentSoft))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.accent.opacity(0.55), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        teacher.addPreparedMaterial(pack)
                        teacher.chooseStartFromBeginning()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            teacher.startLesson()
                        }
                    }) {
                        Label("选用并从头开课", systemImage: "play.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color.white)
        }
        .frame(width: 660, height: 560)
        .background(CodexTheme.canvasBg)
    }
}


// MARK: - Module Customization Sheet (可插拔功能模块管理)

struct ModuleManagerSheet: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("可插拔功能模块管理 · 《\(teacher.currentCourse.name)》")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("自由勾选当前学科顶栏显示的功能模块；切换学科时会自动挂载该学科预设模块。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("恢复学科默认") {
                    teacher.resetDefaultModules()
                }
                .buttonStyle(.bordered)
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))
            }
            .padding(20)

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(LearningModule.allCases) { mod in
                        let isOn = teacher.enabledModules.contains(mod)
                        Button(action: { teacher.toggleModule(mod) }) {
                            HStack(spacing: 12) {
                                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 16))
                                    .foregroundStyle(isOn ? CodexTheme.accent : CodexTheme.textTertiary)

                                Image(systemName: mod.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(mod.displayTitle)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(CodexTheme.textPrimary)
                                        Text(mod.groupTitle)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(CodexTheme.textSecondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(CodexTheme.surfaceSecondary))
                                    }
                                    Text(mod.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 9).fill(isOn ? CodexTheme.accentSoft.opacity(0.45) : Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(isOn ? CodexTheme.accent.opacity(0.5) : CodexTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 560, height: 540)
        .background(CodexTheme.canvasBg)
    }
}

// MARK: - New Custom Subject Course Creator Sheet (新建任意学科课程)

struct NewCourseSheet: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var category: SubjectCategory = .science
    @State private var topic: String = ""
    @State private var keyPointsRaw: String = ""
    @State private var selectedModules: Set<LearningModule> = Set(SubjectCategory.science.defaultModules)

    private let quickPresets: [(title: String, cat: SubjectCategory, topic: String, points: String)] = [
        ("高三地理 · 大气环流与季风气候", .humanities, "三圈环流与东亚季风成因", "气压带风带季节移动, 海陆热力性质差异, 季风气候对农业影响"),
        ("大学物理 · 电磁感应与楞次定律", .science, "磁通量变化与感应电流方向判定", "增反减同四字口诀, 阻碍相对运动(来拒去留), 法拉第电磁感应定律 E=nΔΦ/Δt"),
        ("高中化学 · 原电池与电解池原理", .science, "氧化还原反应与电极反应式书写", "负极失电子氧化反应, 阳离子向正极移动, 盐桥作用与电荷守恒"),
        ("中国美术史 · 宋代山水画三远法", .art, "郭熙《林泉高致》高远、深远、平远", "高远之势突兀(仰视), 深远之意重叠(纵深), 平远之意冲融(俯视散点透视)"),
        ("高中古诗文 · 杜甫沉郁顿挫诗风", .humanities, "《登高》意象组合与平仄对仗精析", "风急天高猿啸哀六重意象, 无边落木萧萧下时空张力, 万里悲秋常作客八重悲意")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("新建学科与一对一语音课程")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("支持语数英物化地生政、音乐、美术、法律、计算机等任意学科，自动生成思维导图与苏格拉底问答脚本。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                Button("创建并进入课堂") {
                    let ordered = LearningModule.allCases.filter { selectedModules.contains($0) }
                    teacher.createCustomCourse(
                        name: name,
                        category: category,
                        topic: topic,
                        keyPointsRaw: keyPointsRaw,
                        selectedModules: ordered
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: 0x18181B))
            }
            .padding(20)

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("一键填充全学科示范模板（点击快速填入）：")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CodexTheme.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(quickPresets, id: \.title) { preset in
                                    Button(action: {
                                        name = preset.title
                                        category = preset.cat
                                        topic = preset.topic
                                        keyPointsRaw = preset.points
                                        selectedModules = Set(preset.cat.defaultModules)
                                    }) {
                                        Text(preset.title)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(CodexTheme.blue)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(CodexTheme.blueSoft))
                                            .overlay(Capsule().stroke(CodexTheme.blue.opacity(0.5), lineWidth: 1.15))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("学科分类")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Picker("", selection: $category) {
                                ForEach(SubjectCategory.allCases) { cat in
                                    Text(cat.rawValue).tag(cat)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: category) { newCat in
                                selectedModules = Set(newCat.defaultModules)
                            }
                        }
                        .frame(width: 180)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("课程名称")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            TextField("例如：高三地理 · 大气环流与季风", text: $name)
                                .codexInputBox()
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("本节核心主线 (Topic)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        TextField("例如：三圈环流形成机制与季风气候判读", text: $topic)
                            .codexInputBox()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("初始知识点列表（用逗号或换行分隔，将自动构建可视化思维导图）")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        TextEditor(text: $keyPointsRaw)
                            .codexEditorBox(height: 76)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("勾选本课程启用的功能模块：")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CodexTheme.textPrimary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(LearningModule.allCases) { mod in
                                let on = selectedModules.contains(mod)
                                Button(action: {
                                    if on && selectedModules.count > 1 {
                                        selectedModules.remove(mod)
                                    } else {
                                        selectedModules.insert(mod)
                                    }
                                }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(on ? CodexTheme.accent : CodexTheme.textTertiary)
                                        Text(mod.displayTitle)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(CodexTheme.textPrimary)
                                        Spacer()
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? CodexTheme.accentSoft.opacity(0.55) : CodexTheme.controlBg))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? CodexTheme.accent : CodexTheme.controlBorder, lineWidth: 1.2))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 620, height: 560)
        .background(CodexTheme.canvasBg)
    }
}


// MARK: - Quick Voice Prosody, Speed & Pitch Popover

struct VoiceProsodyPopoverView: View {
    @ObservedObject var teacher: Teacher
    @Environment(\.dismiss) private var dismiss

    private let presets: [(name: String, icon: String, rate: Double, pitch: Double, intonation: Double, colloquial: Bool)] = [
        ("温和同桌", "face.smiling", 1.00, 0.0, 0.85, true),
        ("抑扬顿挫", "waveform.path.ecg", 1.06, 0.8, 1.05, true),
        ("慢速细讲", "tortoise.fill", 0.86, -0.5, 0.78, true),
        ("干练冲刺", "bolt.fill", 1.25, 0.5, 0.82, true),
        ("低沉播客", "mic.badge.plus", 0.96, -2.2, 0.88, true)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("语音语速 · 音调高低 · 语气风格调节")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("拖动语速/音量滑块可在老师说话时实时生效；切换音调或抑扬顿挫将在下一句生效。")
                        .font(.system(size: 11))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                Button("重置默认") {
                    teacher.applyTonePreset(name: "温和同桌", rate: 1.00, pitch: 0.0, intonation: 0.85, colloquial: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // One-click Tone Presets
            VStack(alignment: .leading, spacing: 6) {
                Text("一键语气预设")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textSecondary)
                HStack(spacing: 6) {
                    ForEach(presets, id: \.name) { p in
                        let selected = teacher.voiceSettings.tonePresetName == p.name
                        Button(action: {
                            teacher.applyTonePreset(name: p.name, rate: p.rate, pitch: p.pitch, intonation: p.intonation, colloquial: p.colloquial)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: p.icon)
                                    .font(.system(size: 10.5))
                                Text(p.name)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .semibold))
                            }
                            .foregroundStyle(selected ? .white : CodexTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .fixedSize()
                            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? CodexTheme.accent : CodexTheme.controlBg))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(selected ? CodexTheme.accent : CodexTheme.controlBorder, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // 1. Speech Rate Slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("语速快慢 (Speed)", systemImage: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    ForEach([0.8, 1.0, 1.15, 1.35], id: \.self) { r in
                        Button(String(format: "%.2gx", r)) {
                            var s = teacher.voiceSettings
                            s.speechRate = r
                            teacher.saveVoiceSettings(s)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    Text(String(format: "%.2fx", teacher.voiceSettings.speechRate))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(CodexTheme.accent)
                        .frame(width: 46, alignment: .trailing)
                }
                Slider(
                    value: Binding(
                        get: { teacher.voiceSettings.speechRate },
                        set: { val in
                            var s = teacher.voiceSettings
                            s.speechRate = val
                            teacher.saveVoiceSettings(s)
                        }
                    ),
                    in: 0.65...1.60,
                    step: 0.05
                )
            }

            // 2. Pitch Semitones Slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("音调高低 (Pitch · 低沉 ⇄ 清亮)", systemImage: "tuningfork")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(String(format: "%+.1f 半音", teacher.voiceSettings.pitchSemitones))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(CodexTheme.blue)
                }
                Slider(
                    value: Binding(
                        get: { teacher.voiceSettings.pitchSemitones },
                        set: { val in
                            var s = teacher.voiceSettings
                            s.pitchSemitones = val
                            teacher.saveVoiceSettings(s)
                        }
                    ),
                    in: -4.5...4.5,
                    step: 0.5
                )
            }

            // 3. Intonation Expressiveness Slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label("语调抑扬顿挫度 (Intonation · 平稳 ⇄ 丰富起伏)", systemImage: "waveform")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(String(format: "%.2f", teacher.voiceSettings.intonation))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(CodexTheme.amber)
                }
                Slider(
                    value: Binding(
                        get: { teacher.voiceSettings.intonation },
                        set: { val in
                            var s = teacher.voiceSettings
                            s.intonation = val
                            s.temperature = String(format: "%.2f", val)
                            teacher.saveVoiceSettings(s)
                        }
                    ),
                    in: 0.50...1.15,
                    step: 0.05
                )
            }

            // 4. Volume Slider, Colloquial Toggle & Instant Voice Track Switcher
            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 11.5))
                    Slider(
                        value: Binding(
                            get: { teacher.voiceSettings.volume },
                            set: { val in
                                var s = teacher.voiceSettings
                                s.volume = val
                                teacher.saveVoiceSettings(s)
                            }
                        ),
                        in: 0.20...1.00
                    )
                    .frame(width: 110)
                    Text("\(Int(teacher.voiceSettings.volume * 100))%")
                        .font(.system(size: 11, design: .monospaced))
                }

                Toggle(
                    "口语化气口与轻笑",
                    isOn: Binding(
                        get: { teacher.voiceSettings.colloquialRewrite },
                        set: { val in
                            var s = teacher.voiceSettings
                            s.colloquialRewrite = val
                            teacher.saveVoiceSettings(s)
                        }
                    )
                )
                .font(.system(size: 11.5, weight: .medium))
            }

            HStack(spacing: 8) {
                Text("合成延迟模式：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textSecondary)

                Button(action: {
                    var s = teacher.voiceSettings
                    s.providerTrack = "local_breeze_mlx"
                    teacher.saveVoiceSettings(s)
                    teacher.toast("已切换：Breeze MLX 微切片边想边说流式 (~230ms)")
                }) {
                    Text("🎙 Breeze 微切片流式")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(teacher.voiceSettings.providerTrack == "local_breeze_mlx" ? .white : CodexTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(teacher.voiceSettings.providerTrack == "local_breeze_mlx" ? CodexTheme.accent : CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(teacher.voiceSettings.providerTrack == "local_breeze_mlx" ? CodexTheme.accent : CodexTheme.controlBorder, lineWidth: 1.15))
                }
                .buttonStyle(.plain)

                Button(action: {
                    var s = teacher.voiceSettings
                    s.providerTrack = "system_instant"
                    teacher.saveVoiceSettings(s)
                    teacher.toast("已切换：⚡️ 极速零延迟系统神经语音 (<60ms 零等待)")
                }) {
                    Text("⚡️ 极速零延迟 (<60ms)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(teacher.voiceSettings.providerTrack == "system_instant" ? .white : CodexTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(teacher.voiceSettings.providerTrack == "system_instant" ? CodexTheme.violet : CodexTheme.controlBg))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(teacher.voiceSettings.providerTrack == "system_instant" ? CodexTheme.violet : CodexTheme.controlBorder, lineWidth: 1.15))
                }
                .buttonStyle(.plain)
            }

            HStack {
                Button(action: { teacher.testVoice(teacher.voiceSettings) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.circle.fill")
                        Text(teacher.voiceBusy ? "正在合成试听…" : "🔊 立即试听当前语速与语调")
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                }
                .buttonStyle(.plain)

                Spacer()

                Button("更多高级设置…") {
                    teacher.showingProsodyPopover = false
                    teacher.showingTopRightProsodyPopover = false
                    dismiss()
                    teacher.showingVoiceSettings = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(18)
        .frame(width: 500)
        .background(Color.white)
    }
}

// MARK: - VoiceSettings Preset Helpers

extension VoiceSettings {
    /// Returns the curated or custom LLM provider preset matching this settings snapshot.
    var activeLLMProviderPreset: CloudLLMProviderPreset {
        CloudLLMProviderCatalog.matchingPreset(
            agentTurnEndpoint: agentTurnEndpoint,
            llmEndpoint: llmEndpoint,
            llmProviderID: llmProviderID
        )
    }

    /// Whether manual URL / model / gateway overrides should open by default.
    var prefersExpandedRemoteAdvancedOptions: Bool {
        let presetID = activeLLMProviderPreset.id
        return CloudLLMProviderCatalog.isCustomPreset(presetID)
            || presetID == CloudLLMProviderCatalog.local8787PresetID
    }

    /// Applies a provider preset without clobbering custom URLs when switching to `custom`.
    mutating func applyCloudProviderPreset(_ preset: CloudLLMProviderPreset) {
        let previousPresetID = activeLLMProviderPreset.id
        llmProviderID = preset.id

        if preset.id == CloudLLMProviderCatalog.local8787PresetID {
            agentTurnEndpoint = preset.endpointURL
            let inferredLLM = CloudLLMProviderCatalog.matchingPreset(
                agentTurnEndpoint: "",
                llmEndpoint: llmEndpoint,
                llmProviderID: ""
            )
            // Keep Zhipu or genuine custom endpoints intact, but switch away from Ollama or
            // incompatible cloud endpoints (e.g., Anthropic / DeepSeek) so local 8787's default
            // GLM model routes to a compatible upstream instead of 127.0.0.1:11434.
            if llmEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (!CloudLLMProviderCatalog.isCustomPreset(inferredLLM.id)
                    && inferredLLM.id != "zhipu") {
                llmEndpoint = "https://open.bigmodel.cn/api/paas/v4/chat/completions"
            }
        } else if !CloudLLMProviderCatalog.isCustomPreset(preset.id) {
            agentTurnEndpoint = ""
            llmEndpoint = preset.endpointURL
        }

        if !preset.models.isEmpty {
            let trimmedModel = llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let modelBelongsToPreset = preset.models.contains(where: { $0.id == trimmedModel })
            if previousPresetID != preset.id || !modelBelongsToPreset || trimmedModel.isEmpty {
                llmModel = preset.defaultModelID
            }
        }
    }
}

// MARK: - Voice & Commercial/Open-Source Settings Sheet

struct VoiceSettingsView: View {
    @ObservedObject var teacher: Teacher
    @ObservedObject private var voiceModelManager = VoiceModelDownloadManager.shared
    @State private var draft: VoiceSettings
    @State private var telemetry = TutorTelemetrySummary(
        totalTurns: 0, scriptedTurns: 0, remoteTurns: 0, fallbackCount: 0,
        avgScriptedLatencyMs: 0, avgRemoteLatencyMs: 0, passRate: 0, totalEstimatedTokens: 0
    )
    @State private var footprintSummary = ""
    @State private var validationMessage = ""
    @State private var isTestingConnection = false
    @State private var connectionMessage = ""
    @State private var connectionSucceeded: Bool? = nil
    @State private var showAdvancedRemoteOptions: Bool
    @State private var showDeveloperAdvancedSettings: Bool = false
    @State private var confirmDeleteLocalVoiceModel = false
    @Environment(\.dismiss) private var dismiss

    init(teacher: Teacher) {
        self.teacher = teacher
        let initialSettings = teacher.voiceSettings
        _draft = State(initialValue: initialSettings)
        _showAdvancedRemoteOptions = State(initialValue: initialSettings.prefersExpandedRemoteAdvancedOptions)
    }

    private func refreshTelemetry() {
        telemetry = TutorEventLog.summarize()
        footprintSummary = TutorEventLog.dataFootprintSummary()
    }

    private func selectCloudPreset(_ preset: CloudLLMProviderPreset) {
        draft.applyCloudProviderPreset(preset)
        showAdvancedRemoteOptions = draft.prefersExpandedRemoteAdvancedOptions
        validationMessage = ""
        connectionMessage = ""
        connectionSucceeded = nil
    }

    private func syncProviderIDFromManualEndpoints() {
        connectionMessage = ""
        connectionSucceeded = nil
        if draft.llmProviderID == CloudLLMProviderCatalog.customPresetID {
            return
        }
        let matched = CloudLLMProviderCatalog.matchingPreset(
            agentTurnEndpoint: draft.agentTurnEndpoint,
            llmEndpoint: draft.llmEndpoint,
            llmProviderID: draft.llmProviderID
        )
        if matched.id != draft.llmProviderID {
            draft.llmProviderID = matched.id
        }
    }

    private func testRemoteConnection() {
        validationMessage = ""
        isTestingConnection = true
        connectionMessage = ""
        connectionSucceeded = nil
        let snapshot = draft.sanitized()
        RemoteAgentDiagnostics.probeConnection(settings: snapshot, activeVerifyGateway: true) { result in
            isTestingConnection = false
            connectionSucceeded = result.connected
            connectionMessage = result.message
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("声音与 AI 老师设置")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("调整老师音色、语速与大模型连接；端口和调试参数已自动收进下方高级选项。")
                        .font(.system(size: 12))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button("取消") { dismiss() }
                        .buttonStyle(.bordered)
                    Button("保存并完成") {
                        let errors = draft.validationErrors()
                        if let first = errors.first {
                            validationMessage = first
                            return
                        }
                        validationMessage = ""
                        if draft.cfgScale.trimmingCharacters(in: .whitespacesAndNewlines) != teacher.voiceSettings.cfgScale.trimmingCharacters(in: .whitespacesAndNewlines) {
                            draft.hasCustomCFG = true
                        }
                        teacher.saveVoiceSettings(draft)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: 0x18181B))
                }
            }
            .padding(22)

            if !validationMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(CodexTheme.red)
                    Text(validationMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CodexTheme.red)
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
                .background(CodexTheme.redSoft)
            }

            Rectangle().fill(CodexTheme.border).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. 老师音色与语速（学习者日常最关心的配置）
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("老师音色与语速")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Spacer()
                            if draft.providerTrack == "local_breeze_mlx" {
                                Text(voiceModelManager.isInstalled ? "本地音色已就绪" : "本机音色未下载")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(voiceModelManager.isInstalled ? CodexTheme.accent : CodexTheme.amber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(voiceModelManager.isInstalled ? CodexTheme.accentSoft : CodexTheme.amberSoft))
                            }
                        }

                        Picker("", selection: $draft.providerTrack) {
                            Text("流畅自然音色 (本机离线)").tag("local_breeze_mlx")
                            Text("极速零延迟 (系统语音)").tag("system_instant")
                            Text("云端实时语音 (Pro)").tag("cloud_realtime_pro")
                        }
                        .pickerStyle(.segmented)

                        HStack(spacing: 12) {
                            Text("讲课语速")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Slider(value: $draft.speechRate, in: 0.70...1.40, step: 0.05)
                            Text(String(format: "%.2fx", draft.speechRate))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CodexTheme.accent)
                                .frame(width: 44, alignment: .trailing)
                        }

                        Toggle(isOn: $draft.colloquialRewrite) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("去念稿感 · 更像同桌口语交流")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                Text("讲课时自动把长书面语拆短并保留思考气口")
                                    .font(.system(size: 11))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }
                        }
                        .toggleStyle(.switch)

                        if voiceModelManager.isDownloading {
                            localVoiceModelSection
                        }

                        HStack(spacing: 10) {
                            Button(action: {
                                let errors = draft.validationErrors()
                                if let first = errors.first {
                                    validationMessage = first
                                    return
                                }
                                validationMessage = ""
                                teacher.testVoice(draft)
                            }) {
                                HStack(spacing: 6) {
                                    if teacher.voiceBusy {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "play.circle.fill")
                                    }
                                    Text(teacher.voiceBusy ? "正在合成语音…" : "试听老师声音")
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x18181B)))
                            }
                            .buttonStyle(.plain)
                            .disabled(teacher.voiceBusy)

                            Spacer()
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))

                    // 2. 连接 AI 老师（服务商 + API Key + 测试连接）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center) {
                            Text("连接 AI 老师")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Spacer()
                            if draft.lessonProviderMode == .remoteAgent {
                                let preset = draft.activeLLMProviderPreset
                                Text("\(preset.shortName) · \(preset.badge)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(CodexTheme.violet)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(CodexTheme.violetSoft))
                            } else {
                                Text("演示课（脚本）")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(CodexTheme.amber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(CodexTheme.amberSoft))
                            }
                        }
                        Picker("", selection: $draft.lessonProviderMode) {
                            ForEach(LessonProviderMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: draft.lessonProviderMode) { newMode in
                            if newMode == .remoteAgent && draft.prefersExpandedRemoteAdvancedOptions {
                                showAdvancedRemoteOptions = true
                                showDeveloperAdvancedSettings = true
                            }
                        }

                        if draft.lessonProviderMode == .remoteAgent {
                            remoteAgentConfigurationSection
                        } else {
                            Text("当前为离线演示课脚本；切到上方「Agent 模式」填入 API Key，即可让 AI 老师按你的回答实时追问。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(CodexTheme.textSecondary)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))

                    // 3. 跨端学习档案同步
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("跨端学习档案同步")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textPrimary)
                            Spacer()
                            if teacher.isSyncingState {
                                ProgressView().controlSize(.mini)
                            }
                            Button("拉取云端") {
                                teacher.syncStateDown()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(teacher.isSyncingState)

                            Button("上传备份") {
                                teacher.syncStateUp()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(CodexTheme.accent)
                            .controlSize(.mini)
                            .disabled(teacher.isSyncingState)
                        }
                        Text(
                            teacher.cloudSyncStatusText.isEmpty
                                ? "可将导图掌握度、近 30 轮对话与高频卡点同步到后端，在多设备间无缝接续学习。"
                                : teacher.cloudSyncStatusText
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))

                    // 4. 开发者与高级网络设置（默认折叠，保留全部专业参数）
                    DisclosureGroup("开发者与高级网络设置（端口 / CFG / Gateway / 遥测）", isExpanded: $showDeveloperAdvancedSettings) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(CodexTheme.accentSoft)
                                        .frame(width: 34, height: 34)
                                    Image(systemName: "cpu")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(CodexTheme.accent)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(draft.providerTrack == "cloud_realtime_pro" ? "云端商用实时语音管线（预留接口）" : "Breeze-TTS-2-mlx-8bit + Apple Speech ASR")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Text(draft.providerTrack == "cloud_realtime_pro" ? "WebRTC 全双工授权接口（未配置时回退本机）" : "本机离线神经语音合成（research-only）")
                                        .font(.system(size: 11))
                                        .foregroundStyle(CodexTheme.textSecondary)
                                }
                                Spacer()
                            }

                            if draft.providerTrack == "local_breeze_mlx" && !voiceModelManager.isDownloading {
                                localVoiceModelSection
                            }

                            if draft.providerTrack == "cloud_realtime_pro" {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("云端 TTS 接口地址")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    TextField("http://127.0.0.1:8787/v1/tts/speech", text: $draft.cloudTTSEndpoint)
                                        .codexInputBox()
                                }
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("本机 MLX 语音服务地址")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                TextField("http://127.0.0.1:8080", text: $draft.baseURL)
                                    .codexInputBox()
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("老师音色与语气设计 (Voice Design Prompt)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CodexTheme.textPrimary)
                                TextEditor(text: $draft.style)
                                    .codexEditorBox(height: 76)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Text("锚定音色 ID：")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    TextField("tutor_warm", text: $draft.anchorVoiceID)
                                        .codexInputBox()
                                        .frame(width: 150)
                                    Text("Temperature：")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    TextField("0.85", text: $draft.temperature)
                                        .codexInputBox()
                                        .frame(width: 72)
                                    Spacer()
                                }

                                HStack(spacing: 10) {
                                    Text("CFG 自由度：")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    TextField("1.0", text: $draft.cfgScale)
                                        .codexInputBox()
                                        .frame(width: 72)
                                    Button("极速 1.0") {
                                        draft.cfgScale = "1.0"
                                        draft.hasCustomCFG = true
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    Button("表现力 1.8") {
                                        draft.cfgScale = "1.8"
                                        draft.hasCustomCFG = true
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    Spacer()
                                }
                            }

                            if draft.lessonProviderMode == .remoteAgent {
                                advancedOverridesDisclosure
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("A/B 教学引擎遥测（来自 events.jsonl）")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Spacer()
                                    Button("刷新指标") { refreshTelemetry() }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                }
                                HStack(spacing: 10) {
                                    Text("总轮次 \(telemetry.totalTurns)")
                                    Text("脚本 \(telemetry.scriptedTurns) (\(String(format: "%.1f", telemetry.avgScriptedLatencyMs))ms)")
                                    Text("Agent \(telemetry.remoteTurns) (\(String(format: "%.1f", telemetry.avgRemoteLatencyMs))ms)")
                                    Text("回退率 \(Int((telemetry.fallbackRate * 100).rounded()))%")
                                    Text("Tokens \(telemetry.totalEstimatedTokens)")
                                }
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(CodexTheme.textSecondary)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("隐私与本地日志清理")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(CodexTheme.textPrimary)
                                    Spacer()
                                    Button("清空学习日志") {
                                        TutorEventLog.clear()
                                        refreshTelemetry()
                                        teacher.toast("已物理清空本地 events.jsonl 学习事件日志")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                Text(footprintSummary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(CodexTheme.textSecondary)
                            }
                        }
                        .padding(.top, 10)
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textSecondary)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CodexTheme.border, lineWidth: 1))
                }
                .padding(22)
            }
        }
        .frame(minWidth: 680, idealWidth: 700, minHeight: 600, idealHeight: 640)
        .background(CodexTheme.canvasBg)
        .onAppear {
            refreshTelemetry()
            voiceModelManager.refreshLocalStatus()
            if voiceModelManager.isDownloading || draft.prefersExpandedRemoteAdvancedOptions {
                showDeveloperAdvancedSettings = true
            }
        }
        .alert("删除本地语音模型？", isPresented: $confirmDeleteLocalVoiceModel) {
            Button("删除（释放 \(VoiceModelDownloadManager.formatByteCount(voiceModelManager.installedSizeBytes))）", role: .destructive) {
                voiceModelManager.deleteAppSupportModelCache()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后将清空 Application Support 下的离线权重，可随时重新下载，不影响笔记、错题与云端语音。")
        }
    }

    @ViewBuilder
    private var remoteAgentConfigurationSection: some View {
        let activePreset = draft.activeLLMProviderPreset
        VStack(alignment: .leading, spacing: 12) {
            providerPresetGrid(activePreset: activePreset)

            if !activePreset.models.isEmpty {
                modelPickerSection(for: activePreset)
            }

            apiKeySection(for: activePreset)

            HStack(spacing: 10) {
                Button(action: testRemoteConnection) {
                    HStack(spacing: 6) {
                        if isTestingConnection {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text(isTestingConnection ? "正在测试连接…" : "测试连接")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CodexTheme.violet)
                .controlSize(.small)
                .disabled(isTestingConnection)

                if !connectionMessage.isEmpty {
                    Text(connectionMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(
                            (connectionSucceeded ?? false) ? CodexTheme.accent : CodexTheme.amber
                        )
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func providerPresetGrid(activePreset: CloudLLMProviderPreset) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("选择模型服务商")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textSecondary)
                Spacer()
                Text(activePreset.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CodexTheme.textTertiary)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5),
                spacing: 8
            ) {
                ForEach(CloudLLMProviderCatalog.allPresets) { preset in
                    let isSelected = activePreset.id == preset.id
                    Button(action: { selectCloudPreset(preset) }) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(preset.shortName)
                                    .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(isSelected ? CodexTheme.violet : CodexTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(CodexTheme.violet)
                                }
                            }
                            Text(preset.badge)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(isSelected ? CodexTheme.violet.opacity(0.85) : CodexTheme.textTertiary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? CodexTheme.violetSoft : CodexTheme.inputBg)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(
                                    isSelected ? CodexTheme.violet : CodexTheme.border,
                                    lineWidth: isSelected ? 1.5 : 1.0
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func modelPickerSection(for activePreset: CloudLLMProviderPreset) -> some View {
        let trimmedModel = draft.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedModelID = trimmedModel.isEmpty ? activePreset.defaultModelID : trimmedModel
        let modelBinding = Binding<String>(
            get: { selectedModelID },
            set: { newValue in
                draft.llmModel = newValue
                connectionMessage = ""
                connectionSucceeded = nil
            }
        )
        let selectedOption = activePreset.models.first(where: { $0.id == selectedModelID })

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Text("选择模型")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
                    .frame(width: 60, alignment: .leading)

                Picker("", selection: modelBinding) {
                    ForEach(activePreset.models) { model in
                        Text(model.displayName).tag(model.id)
                    }
                    if !activePreset.models.contains(where: { $0.id == selectedModelID }) {
                        Text("\(selectedModelID)（手动指定）").tag(selectedModelID)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let summary = selectedOption?.summary {
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(CodexTheme.textSecondary)
                    .padding(.leading, 70)
            }
        }
    }

    @ViewBuilder
    private func apiKeySection(for activePreset: CloudLLMProviderPreset) -> some View {
        if activePreset.requiresAPIKey || activePreset.id == CloudLLMProviderCatalog.local8787PresetID {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("API Key")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Spacer()
                    Text("存 macOS 钥匙串 · 本地加密保存")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                }
                SecureField(activePreset.apiKeyPlaceholder, text: $draft.llmAPIKey)
                    .codexInputBox()
                    .onChange(of: draft.llmAPIKey) { _ in
                        connectionMessage = ""
                        connectionSucceeded = nil
                    }
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 11.5))
                    .foregroundStyle(CodexTheme.accent)
                Text("本机 Ollama 服务免填 API Key，确保本机 11434 端口已启动即可。")
                    .font(.system(size: 11))
                    .foregroundStyle(CodexTheme.textSecondary)
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var advancedOverridesDisclosure: some View {
        DisclosureGroup("高级自定义（手填 URL / 模型名 / 专项网关）", isExpanded: $showAdvancedRemoteOptions) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ModelGateway 接口地址 & 手动模型名")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CodexTheme.textSecondary)
                    HStack(spacing: 10) {
                        TextField("ModelGateway 地址 (https://... 或本机地址)", text: $draft.llmEndpoint)
                            .codexInputBox()
                            .onChange(of: draft.llmEndpoint) { _ in
                                syncProviderIDFromManualEndpoints()
                            }
                        TextField("模型名 (如 deepseek-flash)", text: $draft.llmModel)
                            .codexInputBox()
                            .frame(width: 185)
                            .onChange(of: draft.llmModel) { _ in
                                connectionMessage = ""
                                connectionSucceeded = nil
                            }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("服务端课堂轮次网关 (POST /v1/lesson/turn，可留空直连上方大模型)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CodexTheme.textSecondary)
                    TextField("留空直连大模型；本地后端可填 http://127.0.0.1:8787/v1/lesson/turn", text: $draft.agentTurnEndpoint)
                        .codexInputBox()
                        .onChange(of: draft.agentTurnEndpoint) { _ in
                            syncProviderIDFromManualEndpoints()
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("远程 /v1/lesson/turn 会话 Token（本地 8787 自动托管可留空）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CodexTheme.textSecondary)
                    SecureField("可选：自定义远程网关会话 Token", text: $draft.sessionToken)
                        .codexInputBox()
                        .onChange(of: draft.sessionToken) { _ in
                            connectionMessage = ""
                            connectionSucceeded = nil
                        }
                }
            }
            .padding(.top, 8)
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(CodexTheme.textSecondary)
    }

    @ViewBuilder
    private var localVoiceModelSection: some View {
        let expectedSizeText = VoiceModelDownloadManager.formatByteCount(VoiceModelDownloadManager.totalExpectedBytes)
        let inferredServer = VoiceModelDownloadManager.effectiveServerBaseURL(
            explicit: draft.voiceModelServerURL,
            agentTurnEndpoint: draft.agentTurnEndpoint,
            cloudTTSEndpoint: draft.cloudTTSEndpoint
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(voiceModelManager.isDownloading ? CodexTheme.blue : (voiceModelManager.isInstalled ? CodexTheme.accent : CodexTheme.amber))
                    .frame(width: 7, height: 7)
                Text("本地语音模型下载与缓存 (\(expectedSizeText))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
                Spacer()
                Text(
                    voiceModelManager.isDownloading
                        ? "下载中 \(Int((voiceModelManager.progress * 100).rounded()))%"
                        : (voiceModelManager.isInstalled ? "本地已就绪" : "未下载")
                )
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(
                    voiceModelManager.isDownloading
                        ? CodexTheme.blue
                        : (voiceModelManager.isInstalled ? CodexTheme.accent : CodexTheme.amber)
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(
                        voiceModelManager.isDownloading
                            ? CodexTheme.blueSoft
                            : (voiceModelManager.isInstalled ? CodexTheme.accentSoft : CodexTheme.amberSoft)
                    )
                )
            }

            HStack(spacing: 8) {
                Text("模型下载源")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CodexTheme.textSecondary)
                Picker("", selection: $draft.voiceModelSource) {
                    ForEach(VoiceModelDownloadSource.allCases) { source in
                        Text(source.title).tag(source.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(voiceModelManager.isDownloading)
            }

            if draft.voiceModelSource == VoiceModelDownloadSource.serverHosted.rawValue
                || draft.voiceModelSource == VoiceModelDownloadSource.githubRelease.rawValue {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(
                        draft.voiceModelSource == VoiceModelDownloadSource.githubRelease.rawValue
                            ? "GitHub / Gitee 镜像目录地址（留空使用 GitHub Releases 默认地址）"
                            : "模型服务器地址（例：https://your-server.example.com，留空沿用上方服务器）",
                        text: $draft.voiceModelServerURL
                    )
                        .codexInputBox()
                        .disabled(voiceModelManager.isDownloading)
                    if draft.voiceModelServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(
                            draft.voiceModelSource == VoiceModelDownloadSource.githubRelease.rawValue
                                ? "将从 GitHub Releases 拉取模型文件；也可下载后点下方「导入本地模型目录…」。"
                                : (inferredServer.isEmpty
                                    ? "请填写已部署 TutorBackend（/v1/tts/model/manifest）的服务器地址。"
                                    : "将自动从当前服务器地址拉取：\(inferredServer)/v1/tts/model/...")
                        )
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                    }
                }
            }

            if voiceModelManager.isDownloading {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: voiceModelManager.progress)
                        .progressViewStyle(.linear)
                    HStack(spacing: 8) {
                        Text(voiceModelManager.currentFileName.isEmpty ? voiceModelManager.statusMessage : "正在下载：\(voiceModelManager.currentFileName)")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("\(VoiceModelDownloadManager.formatByteCount(voiceModelManager.downloadedBytes)) / \(VoiceModelDownloadManager.formatByteCount(voiceModelManager.totalBytes))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CodexTheme.textPrimary)
                            .monospacedDigit()
                        Button("取消下载") {
                            voiceModelManager.cancelDownload()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else {
                Text(voiceModelManager.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(CodexTheme.textSecondary)

                HStack(spacing: 8) {
                    if !voiceModelManager.isInstalled {
                        Button(action: startLocalVoiceModelDownload) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text("下载语音模型到本地 (\(expectedSizeText))")
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(CodexTheme.accent))
                        }
                        .buttonStyle(.plain)

                        Button("导入本地模型目录…") {
                            chooseLocalVoiceModelDirectory()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button("在 Finder 中查看") {
                            voiceModelManager.revealInFinder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("校验并补全模型") {
                            startLocalVoiceModelDownload()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("导入本地目录…") {
                            chooseLocalVoiceModelDirectory()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if voiceModelManager.isRemovableAppSupportInstall {
                            Button("删除释放空间") {
                                confirmDeleteLocalVoiceModel = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .foregroundStyle(CodexTheme.red)
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Text("开源包与离线脚本：")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CodexTheme.textTertiary)
                    Button("打开 GitHub Releases") {
                        if let url = URL(string: "https://github.com/knnybb/oneByone/releases") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                    Button("打开 Gitee 仓库") {
                        if let url = URL(string: "https://gitee.com/knnybb/oneByone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                    Spacer()
                }
            }

            if !voiceModelManager.errorMessage.isEmpty {
                Text(voiceModelManager.errorMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CodexTheme.red)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(CodexTheme.inputBg))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CodexTheme.border, lineWidth: 1))
    }

    private func startLocalVoiceModelDownload() {
        let source = VoiceModelDownloadSource(rawValue: draft.voiceModelSource) ?? .hfMirror
        let serverURL = source == .githubRelease
            ? draft.voiceModelServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
            : VoiceModelDownloadManager.effectiveServerBaseURL(
                explicit: draft.voiceModelServerURL,
                agentTurnEndpoint: draft.agentTurnEndpoint,
                cloudTTSEndpoint: draft.cloudTTSEndpoint
            )
        voiceModelManager.startDownload(
            source: source,
            serverBaseURL: serverURL,
            sessionToken: draft.sessionToken,
            targetCacheRoot: voiceModelManager.installedCacheRoot
        )
    }

    private func chooseLocalVoiceModelDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "导入模型目录"
        panel.message = "请选择已从 GitHub / Gitee / HF-Mirror 下载并解压的 Breeze-TTS-2-mlx-8bit 目录"
        if panel.runModal() == .OK, let url = panel.url {
            voiceModelManager.importLocalModelDirectory(from: url)
        }
    }
}

// MARK: - First-Launch "连接 AI 老师" Onboarding Sheet

struct AIOnboardingSheet: View {
    @ObservedObject var teacher: Teacher
    @State private var draft: VoiceSettings
    @State private var isTesting = false
    @State private var statusMessage = ""
    @State private var testPassed = false

    init(teacher: Teacher) {
        self.teacher = teacher
        var initial = teacher.voiceSettings
        if initial.llmProviderID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let recommended = CloudLLMProviderCatalog.allPresets.first {
                initial.applyCloudProviderPreset(recommended)
            }
        }
        _draft = State(initialValue: initial)
    }

    private var activePreset: CloudLLMProviderPreset {
        draft.activeLLMProviderPreset
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(CodexTheme.violetSoft)
                        .frame(width: 44, height: 44)
                    Image(systemName: "sparkles")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(CodexTheme.violet)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("连接 AI 老师")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                    Text("当前处于「演示课（脚本）」模式。填入大模型 API Key 并测通后，将自动切换为真正能听懂你回答、动态出题与写板书的一对一 AI 老师。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("1. 选择大模型服务商")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                    spacing: 8
                ) {
                    ForEach(CloudLLMProviderCatalog.allPresets) { preset in
                        let selected = activePreset.id == preset.id
                        Button(action: {
                            draft.applyCloudProviderPreset(preset)
                            statusMessage = ""
                            testPassed = false
                        }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.shortName)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .semibold))
                                    .foregroundStyle(selected ? CodexTheme.violet : CodexTheme.textPrimary)
                                    .lineLimit(1)
                                Text(preset.badge)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(CodexTheme.textTertiary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? CodexTheme.violetSoft : Color.white))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(selected ? CodexTheme.violet : CodexTheme.border, lineWidth: selected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !activePreset.models.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("模型选择")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CodexTheme.textSecondary)
                    Picker("模型", selection: $draft.llmModel) {
                        ForEach(activePreset.models) { model in
                            Text(model.displayName).tag(model.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(activePreset.requiresAPIKey ? "2. 填写 API Key（将安全存入 macOS 钥匙串）" : "2. 本地模型免 API Key")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)

                if activePreset.requiresAPIKey {
                    SecureField("输入 \(activePreset.shortName) API Key…", text: $draft.llmAPIKey)
                        .textFieldStyle(.roundedBorder)
                } else {
                    Text("已选择本地免 Key 服务商（\(activePreset.shortName)），直接点下方测试连接即可。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                }
            }

            if !statusMessage.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: testPassed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(testPassed ? CodexTheme.accent : CodexTheme.amber)
                    Text(statusMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(testPassed ? CodexTheme.accent : CodexTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(testPassed ? CodexTheme.accentSoft : CodexTheme.amberSoft))
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button("跳过，先体验演示课") {
                    teacher.dismissAIOnboarding()
                }
                .buttonStyle(.bordered)

                Button("更多高级设置…") {
                    teacher.dismissAIOnboarding()
                    teacher.showingVoiceSettings = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(CodexTheme.textSecondary)

                Spacer()

                Button(action: runConnectionTestAndEnable) {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.fill")
                        }
                        Text(isTesting ? "正在测试连接…" : "测试连接并启用 AI 老师")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CodexTheme.violet)
                .disabled(isTesting || (activePreset.requiresAPIKey && draft.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(22)
        .frame(width: 560, height: 470)
        .background(CodexTheme.canvasBg)
    }

    private func runConnectionTestAndEnable() {
        var candidate = draft
        candidate.lessonProviderMode = .remoteAgent
        candidate = candidate.sanitized()
        isTesting = true
        statusMessage = ""
        testPassed = false

        RemoteAgentDiagnostics.probeConnection(settings: candidate, activeVerifyGateway: true) { result in
            isTesting = false
            statusMessage = result.message
            testPassed = result.connected
            if result.connected {
                teacher.saveVoiceSettings(candidate)
                teacher.isRemoteAgentReachable = true
                teacher.remoteAgentStatusText = result.message
                teacher.toast("AI 老师已连接并自动启用：\(activePreset.shortName)")
                teacher.dismissAIOnboarding()
            }
        }
    }
}


import SwiftUI
import AppKit

// MARK: - Built-in Markdown Notes Workspace (content-first, minimal chrome)
//
// Layout principle: the note body is the hero. Only three always-visible controls:
//   sidebar: [新建]  main: [编辑/完成] [图谱]   — everything else lives in "…" menus or context menus.

struct MarkdownNotesWorkspaceView: View {
    @ObservedObject var teacher: Teacher
    var onJumpToGraphNode: ((String) -> Void)? = nil

    @State private var searchQuery: String = ""
    @State private var showSidebar: Bool = true
    @State private var showLinks: Bool = false
    @State private var notePendingDelete: BuiltInStudyNote? = nil

    private var activeNote: BuiltInStudyNote? { teacher.activeBuiltInNote }
    private var isEditing: Bool { teacher.isEditingBuiltInNote }

    private var filteredNotes: [BuiltInStudyNote] {
        let raw = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return teacher.displayedNotes }
        if raw.hasPrefix("#") {
            let tag = String(raw.dropFirst())
            return teacher.displayedNotes.filter { note in
                note.tags.contains { $0.lowercased().contains(tag) }
            }
        }
        return teacher.displayedNotes.filter { note in
            note.title.lowercased().contains(raw) || note.content.lowercased().contains(raw)
        }
    }

    private var resolvedNoteTitleSet: Set<String> {
        Set((teacher.builtInNotes + teacher.allCoursesNotes).map { $0.title.lowercased() })
    }

    private var quickWikiLinkCandidates: [String] {
        var titles: [String] = []
        var seen = Set<String>()
        func push(_ raw: String) {
            let clean = raw.replacingOccurrences(of: "📄 ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { return }
            titles.append(clean)
        }
        for note in teacher.displayedNotes { push(note.title) }
        func walk(_ node: KnowledgeNode) {
            push(node.title)
            node.children.forEach(walk)
        }
        walk(teacher.currentCourse.knowledgeRoot)
        return titles
    }

    private var autocompleteSuggestions: [String] {
        let draft = teacher.builtInNoteDraftContent
        guard let openRange = draft.range(of: "[[", options: .backwards) else { return [] }
        let tail = String(draft[openRange.upperBound...])
        if tail.contains("]]") || tail.contains("\n") || tail.count > 24 { return [] }
        let prefix = tail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = quickWikiLinkCandidates.filter { prefix.isEmpty || $0.lowercased().contains(prefix) }
        return Array(matches.prefix(6))
    }

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                sidebar
                    .frame(width: 224)
                Rectangle()
                    .fill(CodexTheme.border.opacity(0.7))
                    .frame(width: 1)
            }
            mainPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 620)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CodexTheme.border, lineWidth: 1))
        .onAppear {
            if teacher.builtInNotes.isEmpty {
                teacher.refreshObsidianGraph()
            }
            if teacher.noteScopeAllCourses && teacher.allCoursesNotes.isEmpty {
                teacher.refreshGlobalVaultData()
            }
        }
        .alert("删除这篇笔记？", isPresented: Binding(
            get: { notePendingDelete != nil },
            set: { if !$0 { notePendingDelete = nil } }
        )) {
            Button("取消", role: .cancel) { notePendingDelete = nil }
            Button("删除", role: .destructive) {
                if let target = notePendingDelete {
                    teacher.deleteBuiltInNote(target)
                }
                notePendingDelete = nil
            }
        } message: {
            if let target = notePendingDelete {
                Text("「\(target.title).md」将被永久删除。")
            }
        }
    }

    // MARK: - Sidebar (file list only)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Text(teacher.noteScopeAllCourses ? "全部笔记" : "本课笔记")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CodexTheme.textPrimary)
                Text("\(filteredNotes.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(CodexTheme.textTertiary)
                Spacer()
                plainIconButton("square.and.pencil", help: "新建笔记") {
                    _ = teacher.createNewBuiltInNote(blankTemplate: true)
                }
                Menu {
                    Button(teacher.noteScopeAllCourses ? "只看本课程笔记" : "查看所有课程笔记") {
                        teacher.noteScopeAllCourses.toggle()
                        if teacher.noteScopeAllCourses {
                            teacher.refreshGlobalVaultData()
                        }
                    }
                    Divider()
                    Button("把本节课堂写入笔记") { _ = teacher.syncToObsidianVault(silent: false) }
                    Button("导入 .md 文件…") { teacher.importMarkdownNotesFromPanel() }
                    Divider()
                    Button("更改存储位置…") { teacher.chooseObsidianVaultFolder() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(CodexTheme.textTertiary)
                TextField("搜索，或输入 #标签", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !searchQuery.isEmpty {
                    Button(action: { searchQuery = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.border, lineWidth: 1))

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if teacher.noteScopeAllCourses {
                        let grouped = Dictionary(grouping: filteredNotes) { $0.courseName.isEmpty ? "通用笔记" : $0.courseName }
                        ForEach(grouped.keys.sorted(), id: \.self) { folder in
                            Text(folder)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(CodexTheme.textTertiary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.top, 10)
                                .padding(.bottom, 2)
                            ForEach(grouped[folder] ?? []) { note in
                                noteRow(note)
                            }
                        }
                    } else {
                        ForEach(filteredNotes) { note in
                            noteRow(note)
                        }
                    }

                    if filteredNotes.isEmpty {
                        Text(searchQuery.isEmpty ? "还没有笔记" : "没有匹配的笔记")
                            .font(.system(size: 12))
                            .foregroundStyle(CodexTheme.textTertiary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 12)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(hex: 0xF8FAFC))
    }

    private func noteRow(_ note: BuiltInStudyNote) -> some View {
        let selected = activeNote?.id == note.id
        return Text(note.title)
            .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? CodexTheme.textPrimary : CodexTheme.textSecondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? CodexTheme.accentSoft.opacity(0.75) : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                teacher.selectBuiltInNote(note.id)
                showLinks = false
            }
            .help(note.title)
            .contextMenu {
                Button("导出 .md…") { teacher.exportBuiltInNoteToMarkdownFile(note) }
                Divider()
                Button("删除", role: .destructive) { notePendingDelete = note }
            }
    }

    // MARK: - Main pane (the hero)

    @ViewBuilder
    private var mainPane: some View {
        if let note = activeNote {
            VStack(spacing: 0) {
                topBar(note: note)
                Rectangle()
                    .fill(CodexTheme.border.opacity(0.55))
                    .frame(height: 1)

                if isEditing {
                    editorPane
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 16) {
                            readerHeader(note: note)
                            MarkdownRichRendererView(
                                markdown: note.content,
                                resolvedNoteTitles: resolvedNoteTitleSet,
                                onClickWikiLink: { teacher.openOrCreateNoteByWikiLink($0) },
                                onToggleCheckbox: { teacher.toggleMarkdownCheckbox(lineIndex: $0) }
                            )
                            linksFooter(note: note)
                        }
                        .padding(.horizontal, 40)
                        .padding(.vertical, 28)
                        .frame(maxWidth: 780, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(CodexTheme.textTertiary)
                Text("选择左侧的笔记，或新建一篇")
                    .font(.system(size: 13))
                    .foregroundStyle(CodexTheme.textSecondary)
                Button("新建笔记") { _ = teacher.createNewBuiltInNote(blankTemplate: true) }
                    .buttonStyle(.borderedProminent)
                    .tint(CodexTheme.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func topBar(note: BuiltInStudyNote) -> some View {
        HStack(spacing: 6) {
            plainIconButton("sidebar.left", help: showSidebar ? "隐藏笔记列表" : "显示笔记列表") {
                withAnimation(.easeInOut(duration: 0.15)) { showSidebar.toggle() }
            }

            Text(note.courseName.isEmpty ? teacher.currentCourse.name : note.courseName)
                .font(.system(size: 11.5))
                .foregroundStyle(CodexTheme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 12)

            if isEditing {
                Button(action: { teacher.saveBuiltInNoteDraft() }) {
                    Text("完成")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(CodexTheme.accent))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("s", modifiers: .command)
                .help("保存 (⌘S)")
            } else {
                plainIconButton("pencil", help: "编辑") { beginEditing(note) }
            }

            plainIconButton("point.3.connected.trianglepath.dotted", help: "在关系图谱中查看") {
                openGraph(for: note)
            }

            Menu {
                if isEditing {
                    Button("插入当前板书") { teacher.appendCurrentBoardToDraft() }
                    Button("插入最近对话") { teacher.appendLatestDialogueToDraft() }
                    Button("放弃修改") { teacher.selectBuiltInNote(note.id) }
                    Divider()
                }
                Button("导出 .md…") { teacher.exportBuiltInNoteToMarkdownFile(note) }
                Divider()
                Button("删除笔记", role: .destructive) { notePendingDelete = note }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CodexTheme.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
    }

    @ViewBuilder
    private func readerHeader(note: BuiltInStudyNote) -> some View {
        let hasOwnH1 = note.content
            .components(separatedBy: .newlines)
            .contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("# ") }
        let visibleTags = note.tags.filter { $0 != "同桌老师" }

        if !hasOwnH1 || !visibleTags.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !hasOwnH1 {
                    Text(note.title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(CodexTheme.textPrimary)
                }
                if !visibleTags.isEmpty {
                    Text(visibleTags.prefix(6).map { "#\($0)" }.joined(separator: "   "))
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.violet.opacity(0.85))
                }
            }
        }
    }

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("标题", text: $teacher.builtInNoteDraftTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(CodexTheme.textPrimary)

            if !autocompleteSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("链接到")
                            .font(.system(size: 11))
                            .foregroundStyle(CodexTheme.textTertiary)
                        ForEach(autocompleteSuggestions, id: \.self) { suggestion in
                            Button(action: { applyWikiLinkAutocomplete(suggestion) }) {
                                Text(suggestion)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(CodexTheme.violet)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(CodexTheme.violetSoft))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            TextEditor(text: $teacher.builtInNoteDraftContent)
                .font(.system(size: 13.5, design: .monospaced))
                .lineSpacing(4)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 22)
        .frame(maxWidth: 780, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Backlinks footer (collapsed by default, like Obsidian's bottom panel)

    @ViewBuilder
    private func linksFooter(note: BuiltInStudyNote) -> some View {
        let backCount = max(note.backlinkMentions.count, note.backlinks.count)
        let unlinkedCount = note.unlinkedMentions.count

        if backCount > 0 || unlinkedCount > 0 {
            VStack(alignment: .leading, spacing: 10) {
                Rectangle()
                    .fill(CodexTheme.border.opacity(0.6))
                    .frame(height: 1)
                    .padding(.top, 24)

                Button(action: { withAnimation(.easeInOut(duration: 0.15)) { showLinks.toggle() } }) {
                    HStack(spacing: 6) {
                        Image(systemName: showLinks ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(unlinkedCount > 0 ? "\(backCount) 个反向链接 · \(unlinkedCount) 处未链接提及" : "\(backCount) 个反向链接")
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(CodexTheme.textTertiary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showLinks {
                    VStack(alignment: .leading, spacing: 4) {
                        if !note.backlinkMentions.isEmpty {
                            ForEach(note.backlinkMentions.prefix(10)) { mention in
                                mentionRow(mention, trailing: nil)
                            }
                        } else {
                            ForEach(note.backlinks, id: \.self) { src in
                                mentionRow(
                                    NoteBacklinkMention(sourceTitle: src, sourcePath: "", lineNumber: 0, snippet: ""),
                                    trailing: nil
                                )
                            }
                        }

                        if unlinkedCount > 0 {
                            Text("未链接提及")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CodexTheme.textTertiary)
                                .padding(.top, 8)
                            ForEach(note.unlinkedMentions.prefix(6)) { mention in
                                mentionRow(mention, trailing: AnyView(
                                    Button("链接") {
                                        teacher.linkUnlinkedMention(
                                            inSourcePath: mention.sourcePath,
                                            targetTitle: note.title,
                                            lineNumber: mention.lineNumber
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(CodexTheme.accent)
                                ))
                            }
                        }
                    }
                }
            }
        }
    }

    private func mentionRow(_ mention: NoteBacklinkMention, trailing: AnyView?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(mention.sourceTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CodexTheme.violet)
                    .lineLimit(1)
                if !mention.snippet.isEmpty {
                    Text(mention.snippet)
                        .font(.system(size: 11.5))
                        .foregroundStyle(CodexTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0xF8FAFC)))
        .contentShape(Rectangle())
        .onTapGesture { teacher.openOrCreateNoteByWikiLink(mention.sourceTitle) }
    }

    // MARK: - Helpers

    private func plainIconButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(CodexTheme.textSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func beginEditing(_ note: BuiltInStudyNote) {
        teacher.builtInNoteDraftTitle = note.title
        teacher.builtInNoteDraftContent = note.content
        teacher.isEditingBuiltInNote = true
    }

    private func openGraph(for note: BuiltInStudyNote) {
        if let onJumpToGraphNode {
            onJumpToGraphNode(note.title)
            return
        }
        if !teacher.enabledModules.contains(.knowledgeMap) {
            teacher.toggleModule(.knowledgeMap)
        }
        teacher.activeModule = .knowledgeMap
        teacher.refreshObsidianGraph()
    }

    private func applyWikiLinkAutocomplete(_ candidate: String) {
        guard let openRange = teacher.builtInNoteDraftContent.range(of: "[[", options: .backwards) else {
            teacher.builtInNoteDraftContent += "[[\(candidate)]] "
            return
        }
        teacher.builtInNoteDraftContent.replaceSubrange(
            openRange.lowerBound..<teacher.builtInNoteDraftContent.endIndex,
            with: "[[\(candidate)]] "
        )
    }
}

// MARK: - Collapsible secondary section (keeps auxiliary tools out of the way)

struct CollapsibleSection<Content: View>: View {
    let title: String
    let systemImage: String
    @State private var isExpanded: Bool
    private let content: Content

    init(_ title: String, systemImage: String, initiallyExpanded: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: { withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() } }) {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                    Image(systemName: systemImage)
                        .font(.system(size: 11))
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(CodexTheme.textTertiary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content
            }
        }
    }
}

// MARK: - Rich Block & Inline Markdown Renderer (Callouts, Interactive Tasks, Tables, Clickable [[WikiLinks]])

private enum MarkdownRenderBlock: Identifiable {
    case heading(id: String, level: Int, text: String)
    case callout(id: String, title: String, lines: [String], tone: CalloutTone)
    case blockquote(id: String, lines: [String])
    case code(id: String, language: String, lines: [String])
    case table(id: String, rows: [[String]])
    case taskItem(id: String, lineIndex: Int, checked: Bool, text: String, indentLevel: Int)
    case bulletItem(id: String, marker: String, text: String, indentLevel: Int)
    case divider(id: String)
    case paragraph(id: String, text: String)

    enum CalloutTone {
        case warning
        case tip
        case info

        var tint: Color {
            switch self {
            case .warning: return CodexTheme.amber
            case .tip: return CodexTheme.accent
            case .info: return CodexTheme.blue
            }
        }

        var bg: Color {
            switch self {
            case .warning: return CodexTheme.amberSoft.opacity(0.6)
            case .tip: return CodexTheme.accentSoft.opacity(0.55)
            case .info: return CodexTheme.blueSoft.opacity(0.6)
            }
        }

        var icon: String {
            switch self {
            case .warning: return "exclamationmark.triangle.fill"
            case .tip: return "lightbulb.fill"
            case .info: return "info.circle.fill"
            }
        }
    }

    var id: String {
        switch self {
        case .heading(let id, _, _),
             .callout(let id, _, _, _),
             .blockquote(let id, _),
             .code(let id, _, _),
             .table(let id, _),
             .taskItem(let id, _, _, _, _),
             .bulletItem(let id, _, _, _),
             .divider(let id),
             .paragraph(let id, _):
            return id
        }
    }
}

struct MarkdownRichRendererView: View {
    let markdown: String
    let resolvedNoteTitles: Set<String>
    let onClickWikiLink: (String) -> Void
    let onToggleCheckbox: (Int) -> Void

    @State private var copiedCodeID: String? = nil

    var body: some View {
        let blocks = parseBlocks(from: markdown)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks) { block in
                renderBlock(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "tutor-wikilink" {
                let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "target" })?.value ?? ""
                if !target.isEmpty {
                    onClickWikiLink(target)
                }
                return .handled
            }
            return .systemAction
        })
    }

    @ViewBuilder
    private func renderBlock(_ block: MarkdownRenderBlock) -> some View {
        switch block {
        case .heading(_, let level, let text):
            inlineText(text, font: headingFont(level), color: CodexTheme.textPrimary)
                .padding(.top, level == 1 ? 2 : 6)

        case .callout(_, let title, let lines, let tone):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: tone.icon)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(tone.tint)
                    Text(title)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(tone.tint)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    inlineText(line, font: .system(size: 12.5), color: CodexTheme.textPrimary)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(tone.bg))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(tone.tint.opacity(0.35), lineWidth: 1)
            )

        case .blockquote(_, let lines):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(CodexTheme.violet.opacity(0.65))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        inlineText(line, font: .system(size: 12.5), color: CodexTheme.textSecondary)
                    }
                }
            }
            .padding(.vertical, 3)

        case .code(let id, let language, let lines):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(language.isEmpty ? "code" : language)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: 0x94A3B8))
                    Spacer()
                    Button(action: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                        copiedCodeID = id
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: copiedCodeID == id ? "checkmark" : "doc.on.doc")
                            Text(copiedCodeID == id ? "已复制" : "复制")
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xCBD5E1))
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(lines.joined(separator: "\n"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xE2E8F0))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x0F172A)))

        case .table(_, let rows):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            inlineText(
                                cell,
                                font: .system(size: 11.5, weight: rIdx == 0 ? .bold : .regular),
                                color: CodexTheme.textPrimary
                            )
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .background(rIdx == 0 ? CodexTheme.controlBg : (rIdx % 2 == 1 ? Color.white : CodexTheme.inputBg))
                    Divider()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(CodexTheme.borderSubtle, lineWidth: 1))

        case .taskItem(_, let lineIndex, let checked, let text, let indentLevel):
            HStack(alignment: .top, spacing: 7) {
                Button(action: { onToggleCheckbox(lineIndex) }) {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(checked ? CodexTheme.accent : CodexTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                inlineText(
                    text,
                    font: .system(size: 12.5),
                    color: checked ? CodexTheme.textTertiary : CodexTheme.textPrimary,
                    strikethrough: checked
                )
            }
            .padding(.leading, CGFloat(indentLevel) * 16)

        case .bulletItem(_, let marker, let text, let indentLevel):
            HStack(alignment: .top, spacing: 6) {
                Text(marker)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(CodexTheme.accent)
                    .frame(minWidth: 14, alignment: .trailing)
                inlineText(text, font: .system(size: 12.5), color: CodexTheme.textPrimary)
            }
            .padding(.leading, CGFloat(indentLevel) * 16)

        case .divider:
            Divider().padding(.vertical, 2)

        case .paragraph(_, let text):
            inlineText(text, font: .system(size: 12.5), color: CodexTheme.textPrimary)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .system(size: 18, weight: .bold)
        case 2: return .system(size: 15, weight: .bold)
        case 3: return .system(size: 13.5, weight: .bold)
        default: return .system(size: 12.5, weight: .bold)
        }
    }

    /// Converts inline Markdown (`**bold**`, `*italic*`, `` `code` ``, `~~strike~~`) + clickable `[[WikiLink]]` tokens.
    private func inlineText(
        _ raw: String,
        font: Font,
        color: Color,
        strikethrough: Bool = false
    ) -> some View {
        // Transform [[Target]] or [[Target|Alias]] -> markdown link `[Target](tutor-wikilink://...)`
        let pattern = #"\[\[([^\[\]|#\n]+)(?:#([^\[\]|\n]*))?(?:\|([^\[\]\n]*))?\]\]"#
        var transformed = raw
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let matches = regex.matches(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw))
            for match in matches.reversed() {
                guard let fullRange = Range(match.range, in: transformed),
                      let targetRange = Range(match.range(at: 1), in: transformed) else { continue }
                let target = String(transformed[targetRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let display: String
                if match.numberOfRanges >= 4, let aliasRange = Range(match.range(at: 3), in: transformed) {
                    let alias = String(transformed[aliasRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                    display = alias.isEmpty ? target : alias
                } else {
                    display = target
                }
                var comps = URLComponents()
                comps.scheme = "tutor-wikilink"
                comps.host = "open"
                comps.queryItems = [URLQueryItem(name: "target", value: target)]
                let linkString = comps.url?.absoluteString ?? ""
                let replacement = linkString.isEmpty ? display : "[\(display)](\(linkString))"
                transformed.replaceSubrange(fullRange, with: replacement)
            }
        }

        var attr = (try? AttributedString(
            markdown: transformed,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)

        for run in attr.runs {
            if let link = run.link, link.scheme == "tutor-wikilink" {
                let rawTarget = URLComponents(url: link, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "target" })?.value ?? ""
                let exists = resolvedNoteTitles.contains(rawTarget.lowercased())
                attr[run.range].foregroundColor = exists ? CodexTheme.violet : CodexTheme.amber
                attr[run.range].underlineStyle = .single
            }
        }

        return Text(attr)
            .font(font)
            .foregroundStyle(color)
            .strikethrough(strikethrough, color: CodexTheme.textTertiary)
            .textSelection(.enabled)
            .lineSpacing(3.5)
    }

    private func parseBlocks(from markdown: String) -> [MarkdownRenderBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var blocks: [MarkdownRenderBlock] = []
        var idx = 0

        // Skip YAML frontmatter neatly (rendered separately as tag chips)
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
            idx = 1
            while idx < lines.count {
                if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                    idx += 1
                    break
                }
                idx += 1
            }
        }

        while idx < lines.count {
            let rawLine = lines[idx]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty || trimmed.hasPrefix("<!--") {
                idx += 1
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                blocks.append(.divider(id: "div-\(idx)"))
                idx += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                let startIdx = idx
                idx += 1
                while idx < lines.count && !lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[idx])
                    idx += 1
                }
                if idx < lines.count { idx += 1 }
                blocks.append(.code(id: "code-\(startIdx)", language: language, lines: codeLines))
                continue
            }

            // Callout or Blockquote
            if trimmed.hasPrefix(">") {
                let startIdx = idx
                var quoteLines: [String] = []
                while idx < lines.count && lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    let body = lines[idx].trimmingCharacters(in: .whitespaces).dropFirst().trimmingCharacters(in: .whitespaces)
                    quoteLines.append(body)
                    idx += 1
                }
                let first = quoteLines.first ?? ""
                if let match = first.range(of: #"^\[!([A-Za-z0-9_-]+)\]"#, options: .regularExpression) {
                    let typeToken = String(first[match]).dropFirst(2).dropLast(1).lowercased()
                    let customTitle = String(first[match.upperBound...]).trimmingCharacters(in: .whitespaces)
                    let tone: MarkdownRenderBlock.CalloutTone
                    let fallbackTitle: String
                    if ["warning", "caution", "danger", "bug", "error"].contains(typeToken) {
                        tone = .warning
                        fallbackTitle = "注意事项"
                    } else if ["tip", "hint", "important", "success", "abstract", "summary"].contains(typeToken) {
                        tone = .tip
                        fallbackTitle = typeToken.uppercased()
                    } else {
                        tone = .info
                        fallbackTitle = "要点笔记"
                    }
                    let contentLines = Array(quoteLines.dropFirst())
                    blocks.append(.callout(
                        id: "callout-\(startIdx)",
                        title: customTitle.isEmpty ? fallbackTitle : customTitle,
                        lines: contentLines.isEmpty ? [customTitle] : contentLines,
                        tone: tone
                    ))
                } else {
                    blocks.append(.blockquote(id: "quote-\(startIdx)", lines: quoteLines))
                }
                continue
            }

            // Table
            if trimmed.hasPrefix("|") {
                let startIdx = idx
                var rows: [[String]] = []
                while idx < lines.count && lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let cur = lines[idx].trimmingCharacters(in: .whitespaces)
                    if cur.range(of: #"^\|[\s:\-\|]+\|$"#, options: .regularExpression) == nil {
                        let cells = cur.split(separator: "|", omittingEmptySubsequences: false)
                            .dropFirst().dropLast()
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                        if !cells.isEmpty { rows.append(cells) }
                    }
                    idx += 1
                }
                if !rows.isEmpty {
                    blocks.append(.table(id: "table-\(startIdx)", rows: rows))
                }
                continue
            }

            // Headings H1-H4
            if let headingRange = trimmed.range(of: #"^(#{1,4})\s+"#, options: .regularExpression) {
                let hashes = trimmed[headingRange].trimmingCharacters(in: .whitespaces).count
                let headingText = String(trimmed[headingRange.upperBound...])
                blocks.append(.heading(id: "h-\(idx)", level: hashes, text: headingText))
                idx += 1
                continue
            }

            // Interactive Task Checkbox (`- [ ]` or `- [x]`)
            let leadingSpaces = rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count
            let indentLevel = min(3, leadingSpaces / 2)
            if trimmed.hasPrefix("- [ ] ") || trimmed == "- [ ]" {
                let body = trimmed.count > 6 ? String(trimmed.dropFirst(6)) : ""
                blocks.append(.taskItem(id: "task-\(idx)", lineIndex: idx, checked: false, text: body, indentLevel: indentLevel))
                idx += 1
                continue
            }
            if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
                let body = String(trimmed.dropFirst(6))
                blocks.append(.taskItem(id: "task-\(idx)", lineIndex: idx, checked: true, text: body, indentLevel: indentLevel))
                idx += 1
                continue
            }

            // Bullet or numbered list
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let body = String(trimmed.dropFirst(2))
                blocks.append(.bulletItem(id: "li-\(idx)", marker: "•", text: body, indentLevel: indentLevel))
                idx += 1
                continue
            }
            if let numRange = trimmed.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                let marker = String(trimmed[numRange]).trimmingCharacters(in: .whitespaces)
                let body = String(trimmed[numRange.upperBound...])
                blocks.append(.bulletItem(id: "ol-\(idx)", marker: marker, text: body, indentLevel: indentLevel))
                idx += 1
                continue
            }

            // Paragraph
            let startIdx = idx
            var paraLines: [String] = []
            while idx < lines.count {
                let curRaw = lines[idx]
                let cur = curRaw.trimmingCharacters(in: .whitespaces)
                let isSpecial = cur.isEmpty
                    || cur == "---"
                    || cur.hasPrefix("```")
                    || cur.hasPrefix(">")
                    || cur.hasPrefix("|")
                    || cur.hasPrefix("<!--")
                    || cur.hasPrefix("- ")
                    || cur.hasPrefix("* ")
                    || cur.range(of: #"^#{1,4}\s+"#, options: .regularExpression) != nil
                    || cur.range(of: #"^\d+\.\s+"#, options: .regularExpression) != nil
                if isSpecial { break }
                paraLines.append(cur)
                idx += 1
            }
            if !paraLines.isEmpty {
                blocks.append(.paragraph(id: "p-\(startIdx)", text: paraLines.joined(separator: "\n")))
            } else {
                idx += 1
            }
        }
        return blocks
    }
}

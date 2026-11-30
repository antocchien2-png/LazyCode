import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            HStack(spacing: 0) {
                if state.sidebarVisible {
                    Sidebar().frame(width: 275)
                }
                MainPanel()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.hair))
                    .padding(.bottom, 6)
                    .padding(.trailing, state.rightPanel == .none ? 6 : 0)
                    .padding(.leading, state.sidebarVisible ? 0 : 6)
                if state.rightPanel != .none {
                    RightPanelView().frame(width: 300)
                }
            }
        }
        .background(Palette.sidebar)
        .ignoresSafeArea()
        .foregroundStyle(Palette.fg)
        .alert("Error", isPresented: Binding(get: { state.errorMessage != nil }, set: { if !$0 { state.errorMessage = nil } })) {
            Button("OK") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }
}

// MARK: Top bar

struct TopBar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ZStack {
            WindowDragArea()
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Color.clear.frame(width: 70)
                    IconButton(symbol: "sidebar.left", help: "Sidebar (⌘B)") { state.sidebarVisible.toggle() }
                    Text("Lazy Code").font(.system(size: 14, weight: .bold))
                    Spacer(minLength: 0)
                }
                .frame(width: state.sidebarVisible ? 275 : 190, alignment: .leading)
                .allowsHitTesting(true)

                Breadcrumb()
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    IconButton(symbol: "gauge.with.dots.needle.33percent", active: state.rightPanel == .usage, help: "Limits (⇧⌘L)") {
                        state.rightPanel = state.rightPanel == .usage ? .none : .usage
                    }
                    IconButton(symbol: "clock.arrow.circlepath", active: state.rightPanel == .history, help: "History (⇧⌘H)") {
                        state.rightPanel = state.rightPanel == .history ? .none : .history
                    }
                    IconButton(symbol: "sidebar.right", active: state.rightPanel != .none, help: "Right panel") {
                        state.rightPanel = state.rightPanel == .none ? .usage : .none
                    }
                }
                .padding(.trailing, 10)
            }
        }
        .frame(height: 40)
    }
}

struct Breadcrumb: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 6) {
            if let group = state.selectedGroup, state.picker == nil {
                Text(folderName(group.projectPath)).foregroundStyle(Palette.fg.opacity(0.85))
                chevron
                Text(state.branch(group.worktreePath)).foregroundStyle(Palette.fg.opacity(0.85))
                chevron
                Text(group.focused?.plugin.shortName ?? "").fontWeight(.semibold)
            } else if let picker = state.picker {
                Text(folderName(picker.projectPath)).foregroundStyle(Palette.fg.opacity(0.85))
                chevron
                Text("New agent").fontWeight(.semibold)
            } else {
                Text("New task").fontWeight(.semibold)
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 8)
        .allowsHitTesting(false)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
    }
}

// MARK: Main panel

struct MainPanel: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ZStack {
            Palette.bg
            if !state.stageGroups.isEmpty {
                StageGrid(groups: state.stageGroups, active: state.picker == nil)
            } else {
                StartPage()
            }
            if let picker = state.picker {
                AgentPickerPage(context: picker)
                    .background(Palette.bg)
            }
        }
    }
}

// MARK: Sidebar

struct Sidebar: View {
    @EnvironmentObject private var state: AppState
    @State private var worktreeForm = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ChipButton(action: { worktreeForm = true }) {
                    Label("Worktree", systemImage: "arrow.triangle.branch")
                }
                .popover(isPresented: $worktreeForm, arrowEdge: .bottom) {
                    WorktreeForm { worktreeForm = false }
                }
                ChipButton(action: { state.chooseFolder() }) {
                    Label("Folder", systemImage: "folder.badge.plus")
                }
                ChipButton(filled: true, action: { state.openPicker() }) {
                    Label("Agent", systemImage: "plus")
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(state.projects, id: \.self) { project in
                        ProjectSection(project: project)
                    }
                }
                .padding(.horizontal, 8)
            }

            SidebarFooter(limits: state.limits)
        }
    }
}

struct ProjectSection: View {
    @EnvironmentObject private var state: AppState
    let project: String
    @State private var hover = false
    @State private var confirmRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").font(.system(size: 13)).foregroundStyle(Palette.fg)
                Text(folderName(project)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if hover {
                    IconButton(symbol: state.collapsed.contains(project) ? "chevron.right" : "chevron.down", size: 11, help: "Collapse") {
                        state.toggleCollapsed(project)
                    }
                    IconButton(symbol: "xmark", size: 11, help: "Remove from list") {
                        if state.groups(for: project).isEmpty { state.removeProject(project) } else { confirmRemove = true }
                    }
                }
            }
            .padding(.leading, 6)
            .frame(height: 30)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { state.toggleCollapsed(project) }
            .contextMenu {
                Button("New agent here") { state.openPicker(project: project) }
                Button("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: project)) }
                Divider()
                Button("Remove from list") { confirmRemove = true }
            }
            .alert("Remove \(folderName(project))?", isPresented: $confirmRemove) {
                Button("Remove", role: .destructive) { state.removeProject(project) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its \(state.groups(for: project).count) running session(s) will be closed. Files are not touched.")
            }

            if !state.collapsed.contains(project) {
                ForEach(state.worktrees(for: project), id: \.self) { tree in
                    WorktreeSection(project: project, path: tree)
                }
            }
        }
        .padding(.bottom, 6)
    }
}

struct WorktreeSection: View {
    @EnvironmentObject private var state: AppState
    let project: String
    let path: String
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 11))
                Text(state.branch(path)).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
                if hover {
                    IconButton(symbol: "plus", size: 11, help: "New agent in this worktree") {
                        state.openPicker(project: project, worktree: path)
                    }
                    if path != project {
                        IconButton(symbol: "trash", size: 11, help: "Remove worktree") {
                            state.requestRemoveWorktree(project: project, path: path)
                        }
                    }
                }
            }
            .foregroundStyle(Palette.fg.opacity(0.75))
            .padding(.leading, 10)
            .frame(height: 24)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .contextMenu {
                Button("New agent here") { state.openPicker(project: project, worktree: path) }
                Button("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                if path != project {
                    Divider()
                    Button("Remove worktree") { state.requestRemoveWorktree(project: project, path: path) }
                }
            }

            ForEach(state.groups(for: project).filter { $0.worktreePath == path }) { group in
                SessionCard(group: group)
            }
        }
    }
}

struct SessionCard: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var group: SessionGroup
    @State private var hover = false

    var body: some View {
        let selected = state.selectedGroupID == group.id && state.picker == nil
        let session = group.focused
        HStack(spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: -4) {
                    ForEach(group.panes) { pane in
                        PluginMark(plugin: pane.plugin, size: 14, dimmed: pane.exited)
                    }
                }
                if let session {
                    Circle()
                        .fill(dotColor(session, selected: selected))
                        .frame(width: 7, height: 7)
                        .offset(x: -3, y: 2)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(session?.taskTitle ?? session?.plugin.shortName ?? "")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? Color.black.opacity(0.6) : Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if hover {
                Button { state.requestClose(group) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selected ? Color.black.opacity(0.6) : Palette.muted)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close this session")
            }
        }
        .foregroundStyle(selected ? Color.black : Palette.fg)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Palette.selected : (hover ? Palette.hover : .clear)))
        .contentShape(Rectangle())
        .padding(.leading, 14)
        .onHover { hover = $0 }
        .onTapGesture { state.selectedGroupID = group.id; state.picker = nil }
        .contextMenu {
            Button("Open in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: group.worktreePath)) }
            Divider()
            Button("Close") { state.requestClose(group) }
        }
    }

    private var subtitle: String {
        guard let session = group.focused else { return "" }
        let names = group.panes.map(\.plugin.shortName)
        let label = names.count > 1 ? names.joined(separator: " + ") : session.plugin.shortName
        return "\(label) · \(session.status)"
    }

    private func dotColor(_ session: Session, selected: Bool) -> Color {
        if session.exited { return Palette.faint }
        if session.isWorking { return Palette.yellow }
        return selected ? .black : Palette.green
    }
}

struct WorktreeForm: View {
    @EnvironmentObject private var state: AppState
    @State private var project = ""
    @State private var branch = ""
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New worktree").font(.system(size: 13, weight: .semibold))
            Picker("Folder", selection: $project) {
                ForEach(state.projects, id: \.self) { Text(folderName($0)).tag($0) }
            }
            TextField("Branch, e.g. feature/login", text: $branch)
                .textFieldStyle(.roundedBorder)
                .onSubmit(create)
            if !project.isEmpty {
                Text("→ \(Shell.displayPath(URL(fileURLWithPath: project).deletingLastPathComponent().path))/\(folderName(project))-worktrees/")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.muted)
            }
            HStack {
                Spacer()
                Button("Cancel", action: done)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(branch.trimmingCharacters(in: .whitespaces).isEmpty || project.isEmpty)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { project = state.selectedGroup?.projectPath ?? state.startProject ?? state.projects.first ?? "" }
    }

    private func create() {
        let name = branch.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !project.isEmpty else { return }
        state.createWorktree(project: project, branch: name)
        done()
    }
}

struct SidebarFooter: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var limits: LimitsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(Palette.hair).frame(height: 1)
            HStack(spacing: 2) {
                IconButton(symbol: "clock.arrow.circlepath", active: state.rightPanel == .history, help: "History") {
                    state.rightPanel = state.rightPanel == .history ? .none : .history
                }
                IconButton(symbol: "gauge.with.dots.needle.33percent", active: state.rightPanel == .usage, help: "Limits") {
                    state.rightPanel = state.rightPanel == .usage ? .none : .usage
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            Button { state.rightPanel = state.rightPanel == .usage ? .none : .usage } label: {
                HStack(spacing: 4) {
                    Text("Claude").foregroundStyle(Palette.muted)
                    Text(limits.summary).foregroundStyle(Palette.fg)
                }
                .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }
}

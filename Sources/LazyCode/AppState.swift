import AppKit
import Combine
import SwiftUI

/// A card in the rail: one or more panes shown side by side, all in one worktree.
final class SessionGroup: ObservableObject, Identifiable {
    let id: UUID
    let projectPath: String
    let worktreePath: String
    @Published var panes: [Session]
    @Published var focusedID: UUID?

    init(id: UUID = UUID(), projectPath: String, worktreePath: String, panes: [Session]) {
        self.id = id
        self.projectPath = projectPath
        self.worktreePath = worktreePath
        self.panes = panes
        focusedID = panes.last?.id
    }

    var focused: Session? { panes.first { $0.id == focusedID } ?? panes.last }
}

struct PickerContext: Equatable {
    var projectPath: String
    var worktreePath: String
}

enum RightPanel: String, Codable {
    case none, usage, history
}

// MARK: Persistence

private struct SavedPane: Codable {
    let pluginID: String
    let cwd: String
    let agentSessionID: String?
    let title: String
}

private struct SavedGroup: Codable {
    let id: UUID
    let projectPath: String
    let worktreePath: String?
    let panes: [SavedPane]
}

private struct SavedState: Codable {
    var projects: [String]
    var groups: [SavedGroup]
    var selectedGroupID: UUID?
    var rightPanel: RightPanel?
    var bypassPermissions: Bool?
    var confirmClose: Bool?
    var lastUsed: [String: Double]?
    var collapsed: [String]?
    var sidebarVisible: Bool?
}

final class AppState: ObservableObject {
    @Published var projects: [String] = []
    @Published var groups: [SessionGroup] = []
    @Published var selectedGroupID: UUID? { didSet { if selectedGroupID != nil { picker = nil } } }
    @Published var picker: PickerContext?
    /// A pane blown up to fill the stage (double-click its header); nil = tiled grid.
    @Published var zoomedGroupID: UUID?
    /// Folder chosen on the start page.
    @Published var startProject: String?
    @Published var rightPanel: RightPanel = .usage { didSet { save() } }
    @Published var bypassPermissions = true { didSet { save() } }
    @Published var sidebarVisible = true { didSet { save() } }
    /// Ask before closing a running session (the alert's "Don't ask again" turns it off).
    @Published var confirmClose = true { didSet { save() } }
    @Published var collapsed: Set<String> = []
    @Published var lastUsed: [String: Double] = [:]
    @Published var installed: Set<String> = []
    @Published var errorMessage: String?

    let limits = LimitsStore()
    let history = HistoryStore()
    private var restoring = false
    private var bag = Set<AnyCancellable>()
    private var branchCache: [String: String] = [:]

    init() {
        restore()
        refreshInstalled()
        history.reload()
    }

    var selectedGroup: SessionGroup? { groups.first { $0.id == selectedGroupID } }

    /// The project whose sessions fill the stage.
    var stageProject: String? { selectedGroup?.projectPath }

    var stageGroups: [SessionGroup] {
        guard let project = stageProject else { return [] }
        let list = groups(for: project)
        if let zoomed = list.first(where: { $0.id == zoomedGroupID }) { return [zoomed] }
        return list
    }

    func toggleZoom(_ group: SessionGroup) {
        zoomedGroupID = zoomedGroupID == group.id ? nil : group.id
        selectedGroupID = group.id
    }

    func groups(for project: String) -> [SessionGroup] {
        groups.filter { $0.projectPath == project }
    }

    /// Worktrees shown under a project: its main checkout plus every worktree with a card.
    func worktrees(for project: String) -> [String] {
        var list = [project]
        for group in groups(for: project) where !list.contains(group.worktreePath) {
            list.append(group.worktreePath)
        }
        return list
    }

    func branch(_ path: String) -> String {
        if let cached = branchCache[path] { return cached }
        let name = Git.branch(path) ?? URL(fileURLWithPath: path).lastPathComponent
        branchCache[path] = name
        return name
    }

    func isAvailable(_ plugin: AgentPlugin) -> Bool {
        guard let binary = plugin.binary else { return true }
        return installed.contains(binary)
    }

    func refreshInstalled() {
        let names = AgentPlugin.all.compactMap(\.binary)
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Shell.installed(names)
            DispatchQueue.main.async { self.installed = found }
        }
    }

    // MARK: Projects

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: Shell.home).appendingPathComponent("Documents")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFolder(url.path)
    }

    /// Adds the folder and shows the agent picker for it.
    func openFolder(_ path: String) {
        addProject(path)
        startProject = path
        if groups.isEmpty {
            selectedGroupID = nil
        } else {
            openPicker(project: path)
        }
    }

    func addProject(_ path: String) {
        if !projects.contains(path) { projects.append(path) }
        save()
    }

    func removeProject(_ path: String) {
        for group in groups(for: path) { closeGroup(group) }
        projects.removeAll { $0 == path }
        collapsed.remove(path)
        if startProject == path { startProject = nil }
        save()
    }

    func toggleCollapsed(_ path: String) {
        if collapsed.contains(path) { collapsed.remove(path) } else { collapsed.insert(path) }
        save()
    }

    func togglePanel(_ panel: RightPanel) {
        rightPanel = rightPanel == panel ? .none : panel
    }

    // MARK: Picker

    func openPicker(project: String? = nil, worktree: String? = nil) {
        let current = selectedGroup
        guard let projectPath = project ?? current?.projectPath ?? startProject ?? projects.first else {
            chooseFolder()
            return
        }
        let tree = worktree ?? (project == nil ? current?.worktreePath : nil) ?? projectPath
        picker = PickerContext(projectPath: projectPath, worktreePath: tree)
    }

    func launch(_ plugin: AgentPlugin, context: PickerContext) {
        let session = Session(
            plugin: plugin, cwd: context.worktreePath,
            agentSessionID: plugin.resumable ? UUID().uuidString.lowercased() : nil,
            resume: false, skipPermissions: bypassPermissions
        )
        add(session, project: context.projectPath)
    }

    func install(_ plugin: AgentPlugin, context: PickerContext) {
        guard let command = plugin.installCommand else { return }
        let session = Session(command: command, cwd: context.worktreePath, title: "Install \(plugin.name)")
        session.onExit = { [weak self] in self?.refreshInstalled() }
        add(session, project: context.projectPath)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.refreshInstalled() }
    }

    func resume(_ entry: HistorySession) {
        let cwd = FileManager.default.fileExists(atPath: entry.project) ? entry.project : Shell.home
        let project = projects.first { cwd.hasPrefix($0) } ?? cwd
        addProject(project)
        let session = Session(
            plugin: .claude, cwd: cwd, agentSessionID: entry.id, resume: true,
            skipPermissions: bypassPermissions, title: String(entry.lastPrompt.prefix(60))
        )
        add(session, project: project)
    }

    /// Every session is its own card; the stage tiles all cards of the selected project.
    private func add(_ session: Session, project: String) {
        lastUsed[project] = Date().timeIntervalSince1970
        let group = SessionGroup(projectPath: project, worktreePath: session.cwd, panes: [session])
        groups.append(group)
        collapsed.remove(project)
        zoomedGroupID = nil
        selectedGroupID = group.id
        picker = nil
        observe(session)
        save()
    }

    private func observe(_ session: Session) {
        session.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &bag)
    }

    // MARK: Closing

    /// Close buttons / ⌘W go through these: running sessions get a confirmation first.
    func requestClose(_ group: SessionGroup) {
        if confirmStop(group.panes, where: group.worktreePath) { closeGroup(group) }
    }

    func requestClosePane(_ session: Session) {
        guard let group = groups.first(where: { $0.panes.contains { $0.id == session.id } }) else { return }
        if group.panes.count == 1 {
            requestClose(group)
        } else if confirmStop([session], where: group.worktreePath) {
            closePane(session)
        }
    }

    func requestCloseFocusedPane() {
        guard let session = selectedGroup?.focused else { return }
        requestClosePane(session)
    }

    func requestRemoveWorktree(project: String, path: String) {
        let running = groups.filter { $0.worktreePath == path }.flatMap(\.panes).filter { !$0.exited }.count
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove worktree \(branch(path))?"
        var info = "The folder \(Shell.displayPath(path)) will be deleted (the branch stays). Git refuses if it has uncommitted changes."
        if running > 0 { info += "\n\n\(running) running session(s) in it will be stopped." }
        alert.informativeText = info
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        removeWorktree(project: project, path: path)
    }

    private func confirmStop(_ panes: [Session], where path: String) -> Bool {
        let running = panes.filter { !$0.exited }
        guard confirmClose, !running.isEmpty else { return true }
        let names = Array(Set(running.map(\.plugin.name))).sorted().joined(separator: " + ")
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = running.count > 1 ? "Close \(running.count) running sessions?" : "Close \(names)?"
        var info = "\(names) is still running in \(folderName(path)) › \(branch(path)). Closing stops it"
        if running.contains(where: { $0.plugin.resumable }) {
            info += " — you can resume it later from History."
        } else {
            info += "."
        }
        if running.contains(where: \.isWorking) {
            info = "⚠︎ It is working right now.\n\n" + info
        }
        alert.informativeText = info
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        let confirmed = alert.runModal() == .alertFirstButtonReturn
        if confirmed, alert.suppressionButton?.state == .on { confirmClose = false }
        return confirmed
    }

    func closePane(_ session: Session) {
        guard let group = groups.first(where: { $0.panes.contains { $0.id == session.id } }) else { return }
        session.close()
        group.panes.removeAll { $0.id == session.id }
        if group.panes.isEmpty {
            removeGroup(group)
        } else {
            group.focusedID = group.panes.last?.id
        }
        save()
    }

    func closeFocusedPane() {
        guard let session = selectedGroup?.focused else { return }
        closePane(session)
    }

    func closeGroup(_ group: SessionGroup) {
        group.panes.forEach { $0.close() }
        removeGroup(group)
        save()
    }

    private func removeGroup(_ group: SessionGroup) {
        let index = groups.firstIndex { $0.id == group.id }
        groups.removeAll { $0.id == group.id }
        if selectedGroupID == group.id {
            if let index, !groups.isEmpty {
                selectedGroupID = groups[min(index, groups.count - 1)].id
            } else {
                startProject = group.projectPath
                selectedGroupID = nil
            }
        }
    }

    func cycle(forward: Bool) {
        guard !groups.isEmpty else { return }
        let index = groups.firstIndex { $0.id == selectedGroupID } ?? 0
        let next = (index + (forward ? 1 : -1) + groups.count) % groups.count
        selectedGroupID = groups[next].id
    }

    func select(index: Int) {
        guard index < groups.count else { return }
        selectedGroupID = groups[index].id
    }

    var runningCount: Int { groups.reduce(0) { $0 + $1.panes.filter { !$0.exited }.count } }

    func closeAll() {
        groups.forEach { $0.panes.forEach { $0.close() } }
    }

    // MARK: Worktrees

    func createWorktree(project: String, branch: String, then launchPicker: Bool = true) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Git.addWorktree(project: project, branch: branch) }
            DispatchQueue.main.async {
                switch result {
                case .success(let path):
                    if launchPicker { self.openPicker(project: project, worktree: path) }
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func removeWorktree(project: String, path: String) {
        for group in groups where group.worktreePath == path { closeGroup(group) }
        do {
            try Git.removeWorktree(project: project, path: path)
            branchCache[path] = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Save / restore

    func save() {
        guard !restoring else { return }
        var state = SavedState(
            projects: projects,
            groups: groups.map { group in
                SavedGroup(id: group.id, projectPath: group.projectPath, worktreePath: group.worktreePath, panes: group.panes.compactMap {
                    guard AgentPlugin.find($0.plugin.id) != nil else { return nil }
                    return SavedPane(pluginID: $0.plugin.id, cwd: $0.cwd, agentSessionID: $0.agentSessionID, title: $0.title)
                })
            },
            selectedGroupID: selectedGroupID,
            rightPanel: rightPanel,
            bypassPermissions: bypassPermissions,
            lastUsed: lastUsed,
            collapsed: Array(collapsed),
            sidebarVisible: sidebarVisible
        )
        state.confirmClose = confirmClose
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: AppPaths.state, options: .atomic) }
    }

    private func restore() {
        guard let data = try? Data(contentsOf: AppPaths.state),
              let state = try? JSONDecoder().decode(SavedState.self, from: data) else { return }
        restoring = true
        defer { restoring = false }
        projects = state.projects
        rightPanel = state.rightPanel ?? .usage
        bypassPermissions = state.bypassPermissions ?? true
        lastUsed = state.lastUsed ?? [:]
        collapsed = Set(state.collapsed ?? [])
        sidebarVisible = state.sidebarVisible ?? true
        confirmClose = state.confirmClose ?? true
        for saved in state.groups {
            let panes: [Session] = saved.panes.compactMap { pane in
                guard FileManager.default.fileExists(atPath: pane.cwd), let plugin = AgentPlugin.find(pane.pluginID) else { return nil }
                var id = pane.agentSessionID
                var resume = false
                if plugin.resumable, let existing = id {
                    if HistoryStore.hasTranscript(existing) { resume = true } else { id = UUID().uuidString.lowercased() }
                }
                return Session(plugin: plugin, cwd: pane.cwd, agentSessionID: id, resume: resume,
                               skipPermissions: bypassPermissions, title: pane.title)
            }
            for (index, pane) in panes.enumerated() {
                let group = SessionGroup(id: index == 0 ? saved.id : UUID(), projectPath: saved.projectPath,
                                         worktreePath: index == 0 ? (saved.worktreePath ?? pane.cwd) : pane.cwd, panes: [pane])
                groups.append(group)
                observe(pane)
            }
        }
        selectedGroupID = groups.contains { $0.id == state.selectedGroupID } ? state.selectedGroupID : groups.first?.id
    }
}

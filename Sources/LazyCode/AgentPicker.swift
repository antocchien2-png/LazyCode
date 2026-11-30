import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Shown when nothing is open: Deck's "Start something new".
struct StartPage: View {
    @EnvironmentObject private var state: AppState
    @State private var dropping = false

    private var project: String? { state.startProject ?? state.projects.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("New task").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.muted)
                    .padding(.bottom, 8)
                Text("Start something new").font(.system(size: 28, weight: .bold))
                    .padding(.bottom, 10)
                Text("Choose a folder, then run an agent. Your work starts there.")
                    .font(.system(size: 14)).foregroundStyle(Palette.fg.opacity(0.85))
                    .padding(.bottom, 28)

                HStack {
                    DropButton(symbol: "folder.fill", title: project.map(folderName) ?? "Choose a folder", large: true,
                               items: folderItems)
                    Spacer()
                    Text("or drop a folder here").font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 10).fill(dropping ? Palette.hover : Palette.sidebar.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(dropping ? Palette.accent : Palette.hair))
                .padding(.bottom, 16)

                AgentGrid(context: project.map { PickerContext(projectPath: $0, worktreePath: $0) },
                          compact: true)
                    .padding(.bottom, 14)

                BypassToggle().padding(.bottom, 34)

                if !recent.isEmpty {
                    Text("Recent workspaces").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.fg.opacity(0.8))
                        .padding(.leading, 8)
                        .padding(.bottom, 8)
                    VStack(spacing: 2) {
                        ForEach(recent, id: \.self) { path in
                            RecentRow(path: path, lastUsed: state.lastUsed[path]) {
                                state.startProject = path
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 50)
            .padding(.top, 46)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropping) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.hasDirectoryPath else { return }
                DispatchQueue.main.async { state.openFolder(url.path) }
            }
            return true
        }
    }

    private var recent: [String] {
        state.projects.sorted { (state.lastUsed[$0] ?? 0) > (state.lastUsed[$1] ?? 0) }
    }

    private var folderItems: [DropItem] {
        var items = state.projects.map { path in
            DropItem(id: path, title: folderName(path), subtitle: Shell.displayPath(path), checked: path == project) {
                state.startProject = path
            }
        }
        items.append(DropItem(id: "__open", title: "Open folder…", symbol: "folder.badge.plus", divider: !items.isEmpty) {
            state.chooseFolder()
        })
        return items
    }
}

private struct RecentRow: View {
    let path: String
    let lastUsed: Double?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "folder").font(.system(size: 14)).foregroundStyle(Palette.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(folderName(path)).font(.system(size: 14))
                    Text(Shell.displayPath(path)).font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                Spacer()
                if let lastUsed {
                    Text(Date(timeIntervalSince1970: lastUsed), format: .relative(presentation: .named))
                        .font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Palette.tabActive : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The "+ Agent" screen: folder, worktree, target, then the agent cards.
struct AgentPickerPage: View {
    @EnvironmentObject private var state: AppState
    @State var context: PickerContext
    @State private var worktrees: [Worktree] = []
    @State private var isRepo = true
    @State private var askBranch = false
    @State private var newBranch = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { state.picker = nil } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.left").font(.system(size: 12))
                        Text("Back").font(.system(size: 13))
                        Text("Esc")
                            .font(.system(size: 10.5, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.hairStrong))
                    }
                    .foregroundStyle(Palette.fg.opacity(0.85))
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    DropButton(symbol: "folder.fill", title: folderName(context.projectPath), items: projectItems)
                    DropButton(symbol: "arrow.triangle.branch", title: branchLabel, items: worktreeItems)
                        .disabled(!isRepo)
                }

                Rectangle().fill(Palette.hair).frame(height: 1)

                AgentGrid(context: context, compact: false)
                BypassToggle()
            }
            .padding(.horizontal, 50)
            .padding(.top, 46)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { loadWorktrees() }
        .onChange(of: context.projectPath) { _, _ in loadWorktrees() }
        .alert("New worktree", isPresented: $askBranch) {
            TextField("Branch, e.g. feature/login", text: $newBranch)
            Button("Create") { createWorktree() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Created in \(Shell.displayPath(URL(fileURLWithPath: context.projectPath).deletingLastPathComponent().path))/\(folderName(context.projectPath))-worktrees/")
        }
    }

    private var branchLabel: String {
        guard isRepo else { return "No git" }
        return worktrees.first { $0.path == context.worktreePath }?.branch ?? state.branch(context.worktreePath)
    }

    private var projectItems: [DropItem] {
        var items = state.projects.map { path in
            DropItem(id: path, title: folderName(path), subtitle: Shell.displayPath(path), checked: path == context.projectPath) {
                context.projectPath = path
                context.worktreePath = path
            }
        }
        items.append(DropItem(id: "__open", title: "Open folder…", symbol: "folder.badge.plus", divider: true) {
            pickFolder()
        })
        return items
    }

    private var worktreeItems: [DropItem] {
        var items = worktrees.map { tree in
            DropItem(id: tree.path, title: tree.branch,
                     subtitle: tree.isMain ? nil : Shell.displayPath(tree.path),
                     checked: tree.path == context.worktreePath) {
                context.worktreePath = tree.path
            }
        }
        items.append(DropItem(id: "__new", title: "New worktree…", symbol: "plus", divider: true) {
            newBranch = ""
            askBranch = true
        })
        return items
    }

    private func loadWorktrees() {
        let project = context.projectPath
        DispatchQueue.global(qos: .userInitiated).async {
            let repo = Git.isRepo(project)
            let list = repo ? Git.worktrees(project) : []
            DispatchQueue.main.async {
                guard project == context.projectPath else { return }
                isRepo = repo
                worktrees = list
                if !list.isEmpty, !list.contains(where: { $0.path == context.worktreePath }) {
                    context.worktreePath = list[0].path
                }
            }
        }
    }

    private func createWorktree() {
        let branch = newBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !branch.isEmpty else { return }
        let project = context.projectPath
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Git.addWorktree(project: project, branch: branch) }
            DispatchQueue.main.async {
                switch result {
                case .success(let path):
                    context.worktreePath = path
                    loadWorktrees()
                case .failure(let error):
                    state.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Open"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        state.addProject(url.path)
        context.projectPath = url.path
        context.worktreePath = url.path
    }
}

struct AgentGrid: View {
    @EnvironmentObject private var state: AppState
    let context: PickerContext?
    let compact: Bool

    private let columns = [GridItem(.adaptive(minimum: 200, maximum: 400), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(AgentPlugin.all) { plugin in
                AgentCard(plugin: plugin, available: state.isAvailable(plugin), compact: compact) {
                    guard let context else { state.chooseFolder(); return }
                    state.launch(plugin, context: context)
                } install: {
                    guard let context else { state.chooseFolder(); return }
                    state.install(plugin, context: context)
                }
            }
        }
    }
}

struct BypassToggle: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Toggle(isOn: $state.bypassPermissions) {
            Text("Bypass permissions").font(.system(size: 12.5))
        }
        .toggleStyle(.checkbox)
        .help("Claude: --dangerously-skip-permissions · Codex: --dangerously-bypass-approvals-and-sandbox")
    }
}

struct AgentCard: View {
    let plugin: AgentPlugin
    let available: Bool
    let compact: Bool
    let open: () -> Void
    let install: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                PluginMark(plugin: plugin, size: 17, dimmed: !available)
                Text(plugin.name).font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(available ? Palette.fg : Palette.muted)
            }
            Spacer(minLength: 14)
            HStack {
                if available {
                    if !compact {
                        Image(systemName: "plus.circle").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "arrow.right").font(.system(size: 13))
                        .foregroundStyle(hover ? Palette.fg : Palette.muted)
                } else {
                    Text("Not installed").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    Spacer()
                    if plugin.installCommand != nil {
                        Button(action: install) {
                            Text("Install").font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Palette.hairStrong))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(height: compact ? 68 : 84)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover && available ? Palette.tabActive : Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(hover && available ? Palette.hairStrong : Palette.hair))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { hover = $0 }
        .onTapGesture { if available { open() } }
        .help(available ? "Run \(plugin.name)" : (plugin.installCommand ?? ""))
    }
}

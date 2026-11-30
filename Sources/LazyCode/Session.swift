import AppKit
import SwiftTerm

enum Theme {
    static let background = NSColor(srgbRed: 0.055, green: 0.055, blue: 0.06, alpha: 1)
    static let foreground = NSColor(srgbRed: 0.90, green: 0.90, blue: 0.90, alpha: 1)
    static let font = NSFont(name: "SF Mono", size: 13) ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
}

/// One terminal pane: an agent (Claude Code, Codex…) or a plain shell.
final class Session: NSObject, ObservableObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    let plugin: AgentPlugin
    let cwd: String
    let branch: String?
    /// Id handed to the agent (Claude --session-id) so the pane can be resumed after a relaunch.
    let agentSessionID: String?
    @Published var title: String
    @Published private(set) var exited = false
    let terminal: LocalProcessTerminalView
    var onExit: (() -> Void)?

    init(plugin: AgentPlugin, cwd: String, agentSessionID: String?, resume: Bool, skipPermissions: Bool, title: String? = nil) {
        self.plugin = plugin
        self.cwd = cwd
        self.branch = Git.branch(cwd)
        self.agentSessionID = agentSessionID
        self.title = title ?? plugin.name
        terminal = DropTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        super.init()
        terminal.font = Theme.font
        terminal.nativeBackgroundColor = Theme.background
        terminal.nativeForegroundColor = Theme.foreground
        terminal.caretColor = NSColor.systemGray
        terminal.processDelegate = self

        let request = LaunchRequest(agentSessionID: agentSessionID, resume: resume, skipPermissions: skipPermissions)
        let shellName = "-" + URL(fileURLWithPath: Shell.userShell).lastPathComponent
        if let command = plugin.launch(request) {
            terminal.startProcess(
                executable: Shell.userShell, args: ["-l", "-i", "-c", "exec " + command],
                environment: Shell.terminalEnvironment(), currentDirectory: cwd
            )
        } else {
            terminal.startProcess(
                executable: Shell.userShell, args: [],
                environment: Shell.terminalEnvironment(), execName: shellName, currentDirectory: cwd
            )
        }
    }

    /// Runs an arbitrary command (e.g. an installer) in a shell pane that stays open afterwards.
    init(command: String, cwd: String, title: String) {
        plugin = .installer
        self.cwd = cwd
        branch = nil
        agentSessionID = nil
        self.title = title
        terminal = DropTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        super.init()
        terminal.font = Theme.font
        terminal.nativeBackgroundColor = Theme.background
        terminal.nativeForegroundColor = Theme.foreground
        terminal.processDelegate = self
        terminal.startProcess(
            executable: Shell.userShell, args: ["-l", "-i", "-c", command + "; exec " + Shell.quote(Shell.userShell) + " -l"],
            environment: Shell.terminalEnvironment(), currentDirectory: cwd
        )
    }

    /// Claude puts a braille spinner in the terminal title while it works.
    var isWorking: Bool {
        guard !exited, let first = title.unicodeScalars.first else { return false }
        return (0x2800...0x28FF).contains(first.value)
    }

    var status: String {
        if exited { return "Exited" }
        return isWorking ? "Working" : "Ready"
    }

    /// Terminal title without the spinner / ✳ prefix, nil when it is just the agent name.
    var taskTitle: String? {
        let trimmed = title.unicodeScalars.drop { scalar in
            !CharacterSet.alphanumerics.contains(scalar) && scalar != "["
        }
        let text = String(String.UnicodeScalarView(trimmed)).trimmingCharacters(in: .whitespaces)
        if text.isEmpty || text == plugin.name || text == plugin.shortName { return nil }
        return text
    }

    func close() {
        guard !exited else { return }
        let pid = terminal.process.shellPid
        if pid > 0 { kill(pid, SIGHUP) }
        terminal.terminate()
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        DispatchQueue.main.async { self.title = clean }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async {
            guard !self.exited else { return }
            self.exited = true
            let code = exitCode.map { " (code \($0))" } ?? ""
            self.terminal.feed(text: "\r\n\u{1b}[2m[Exited\(code) — ⌘W to close]\u{1b}[0m\r\n")
            self.onExit?()
        }
    }
}

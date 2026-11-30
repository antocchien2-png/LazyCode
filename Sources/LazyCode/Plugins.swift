import SwiftUI

/// One agent the "+" picker can start. Adding an agent = adding one entry to `AgentPlugin.all`.
struct AgentPlugin: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let tint: Color
    /// Command looked up in the login shell; nil = always available (plain shell).
    let binary: String?
    let installCommand: String?
    /// Builds the shell command for a pane; nil means "just an interactive shell".
    let launch: (LaunchRequest) -> String?
    /// Whether this agent can be resumed later by an id we hand it at launch.
    let resumable: Bool

    static let claude = AgentPlugin(
        id: "claude",
        name: "Claude Code",
        symbol: "asterisk",
        tint: Color(red: 0.85, green: 0.47, blue: 0.34),
        binary: "claude",
        installCommand: "npm install -g @anthropic-ai/claude-code",
        launch: { request in
            var parts = ["claude"]
            if let id = request.agentSessionID {
                parts += request.resume ? ["--resume", id] : ["--session-id", id]
            }
            parts += ["--settings", Shell.quote(LimitsStore.claudeSettingsJSON())]
            if request.skipPermissions { parts.append("--dangerously-skip-permissions") }
            return parts.joined(separator: " ")
        },
        resumable: true
    )

    static let codex = AgentPlugin(
        id: "codex",
        name: "Codex",
        symbol: "hexagon",
        tint: Color(red: 0.62, green: 0.66, blue: 0.95),
        binary: "codex",
        installCommand: "npm install -g @openai/codex",
        launch: { request in
            request.skipPermissions ? "codex --dangerously-bypass-approvals-and-sandbox" : "codex"
        },
        resumable: false
    )

    /// Not offered in the picker; only used for installer panes.
    static let installer = AgentPlugin(
        id: "installer",
        name: "Cài đặt",
        symbol: "apple.terminal",
        tint: Color(white: 0.85),
        binary: nil,
        installCommand: nil,
        launch: { _ in nil },
        resumable: false
    )

    static let all: [AgentPlugin] = [.claude, .codex]

    static func find(_ id: String) -> AgentPlugin? {
        all.first { $0.id == id }
    }

    /// Short name on session cards ("Claude", "Codex").
    var shortName: String { id == "claude" ? "Claude" : name }
}

struct LaunchRequest {
    let agentSessionID: String?
    let resume: Bool
    let skipPermissions: Bool
}

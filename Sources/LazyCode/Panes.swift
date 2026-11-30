import AppKit
import SwiftUI

/// Tiles every session of the stage project in one screen, Deck-style:
/// 1 → full, 2–3 → columns, 4 → 2×2, 5–6 → 3×2, 7–9 → 3×3, then 4 per row.
struct StageGrid: View {
    @EnvironmentObject private var state: AppState
    let groups: [SessionGroup]
    let active: Bool

    static func columns(for count: Int) -> Int {
        switch count {
        case ...3: return max(count, 1)
        case 4: return 2
        case 5...9: return 3
        default: return 4
        }
    }

    var body: some View {
        let columns = Self.columns(for: groups.count)
        let rows = stride(from: 0, to: groups.count, by: columns).map { Array(groups[$0..<min($0 + columns, groups.count)]) }
        VStack(spacing: 1) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 1) {
                    ForEach(row) { group in
                        if let session = group.focused {
                            PaneView(session: session, group: group,
                                     focused: state.selectedGroupID == group.id,
                                     active: active, tiled: groups.count > 1)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            }
        }
        .background(Palette.hairStrong)
    }
}

struct PaneView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var session: Session
    let group: SessionGroup
    let focused: Bool
    let active: Bool
    let tiled: Bool
    @State private var hover = false

    var body: some View {
        let zoomed = state.zoomedGroupID == group.id
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                PluginMark(plugin: session.plugin, size: 12, dimmed: session.exited)
                Text(session.plugin.shortName).font(.system(size: 12.5, weight: .semibold))
                if let task = session.taskTitle {
                    Text(task).font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                if group.worktreePath != group.projectPath {
                    Label(state.branch(group.worktreePath), systemImage: "arrow.triangle.branch")
                        .font(.system(size: 11)).foregroundStyle(Palette.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if hover || focused {
                    if tiled || zoomed {
                        IconButton(symbol: zoomed ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                   size: 10, help: zoomed ? "Back to grid (double-click)" : "Maximize (double-click)") {
                            state.toggleZoom(group)
                        }
                    }
                    IconButton(symbol: "xmark", size: 10, help: "Close (⌘W)") { state.requestClosePane(session) }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(height: 34)
            .foregroundStyle(focused || !tiled ? Palette.fg : Palette.fg.opacity(0.6))
            .background(focused && tiled ? Palette.tabActive : Palette.sidebar)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hair).frame(height: 1) }
            .overlay(alignment: .top) {
                if focused && tiled { Rectangle().fill(session.plugin.tint).frame(height: 2) }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { state.toggleZoom(group) }
            .onTapGesture { state.selectedGroupID = group.id }
            .onHover { hover = $0 }

            TerminalHost(session: session, focus: focused && active)
                .padding(.leading, 6)
                .padding(.top, 4)
                .background(Palette.bg)
                .opacity(focused || !tiled ? 1 : 0.82)
        }
    }
}

/// Agent logo: Claude's orange asterisk, otherwise the plugin symbol.
struct PluginMark: View {
    let plugin: AgentPlugin
    var size: CGFloat = 13
    var dimmed = false

    var body: some View {
        if plugin.id == AgentPlugin.claude.id {
            ClaudeBurst()
                .stroke(dimmed ? Palette.muted : Palette.claude, style: StrokeStyle(lineWidth: max(1.4, size / 7), lineCap: .round))
                .frame(width: size + 3, height: size + 3)
        } else {
            Image(systemName: plugin.symbol)
                .font(.system(size: size, weight: .heavy))
                .foregroundStyle(dimmed ? Palette.muted : plugin.tint)
                .frame(width: size + 4, height: size + 4)
        }
    }
}

/// Claude's starburst: uneven rays from the centre.
struct ClaudeBurst: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let lengths: [CGFloat] = [1, 0.78, 0.95, 0.72, 1, 0.84, 0.92, 0.75, 1, 0.8, 0.9, 0.7]
        var path = Path()
        for (index, length) in lengths.enumerated() {
            let angle = CGFloat(index) / CGFloat(lengths.count) * .pi * 2 + 0.2
            path.move(to: CGPoint(x: center.x + cos(angle) * radius * 0.18, y: center.y + sin(angle) * radius * 0.18))
            path.addLine(to: CGPoint(x: center.x + cos(angle) * radius * length, y: center.y + sin(angle) * radius * length))
        }
        return path
    }
}

/// Hosts the session's long-lived terminal view (it survives tab switches).
struct TerminalHost: NSViewRepresentable {
    let session: Session
    let focus: Bool

    func makeNSView(context: Context) -> TerminalContainer {
        let container = TerminalContainer()
        container.attach(session.terminal)
        return container
    }

    func updateNSView(_ container: TerminalContainer, context: Context) {
        container.attach(session.terminal)
        guard focus else { return }
        let terminal = session.terminal
        DispatchQueue.main.async {
            if let window = terminal.window, window.firstResponder !== terminal {
                window.makeFirstResponder(terminal)
            }
        }
    }
}

final class TerminalContainer: NSView {
    func attach(_ terminal: NSView) {
        guard terminal.superview !== self else { return }
        terminal.removeFromSuperview()
        terminal.translatesAutoresizingMaskIntoConstraints = true
        terminal.autoresizingMask = [.width, .height]
        terminal.frame = bounds
        addSubview(terminal)
    }

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
    }
}

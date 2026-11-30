import SwiftUI

struct RightPanelView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            switch state.rightPanel {
            case .usage: UsagePanel(store: state.limits)
            case .history: HistoryPanel(store: state.history)
            case .none: EmptyView()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: Usage

private struct UsagePanel: View {
    @ObservedObject var store: LimitsStore

    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                VStack(alignment: .leading, spacing: 12) {
                    Text("Remaining allowance").font(.system(size: 14, weight: .semibold))
                    HStack(spacing: 8) {
                        PluginMark(plugin: .claude, size: 13)
                        Text("Claude Code").font(.system(size: 13.5))
                        Spacer()
                        if let capture = store.capture {
                            Text(Date(timeIntervalSince1970: capture.observedAt), format: .relative(presentation: .named))
                                .font(.system(size: 10.5)).foregroundStyle(Palette.muted)
                        }
                    }
                    if let capture = store.capture {
                        HStack(spacing: 10) {
                            AllowanceCard(label: "5-hour", window: capture.fiveHour, now: timeline.date)
                            AllowanceCard(label: "Weekly", window: capture.sevenDay, now: timeline.date)
                        }
                    } else {
                        Text("No numbers yet — Claude reports them after the first reply in a session opened from Lazy Code.")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
            }
        }
    }
}

private struct AllowanceCard: View {
    let label: String
    let window: LimitWindow?
    let now: Date

    var body: some View {
        let remaining = LimitsStore.remaining(window, now: now)
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 11)).foregroundStyle(Palette.fg.opacity(0.8))
            Text(remaining.map { "\(Int($0.rounded()))%" } ?? "—").font(.system(size: 22, weight: .semibold))
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.hair)
                    Capsule().fill(color(remaining)).frame(width: proxy.size.width * CGFloat((remaining ?? 0) / 100))
                }
            }
            .frame(height: 4)
            Text(resetText).font(.system(size: 11)).foregroundStyle(Palette.fg.opacity(0.75))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.hair))
    }

    private var resetText: String {
        guard let window else { return " " }
        let left = Date(timeIntervalSince1970: window.resetsAt).timeIntervalSince(now)
        guard left > 0 else { return "Reset" }
        let hours = Int(left) / 3600
        let minutes = (Int(left) % 3600) / 60
        if hours >= 24 { return "Resets in \(hours / 24)d \(hours % 24)h" }
        return hours > 0 ? "Resets in \(hours)h \(minutes)m" : "Resets in \(minutes)m"
    }

    private func color(_ remaining: Double?) -> Color {
        guard let remaining else { return Palette.faint }
        return remaining <= 15 ? Palette.red : (remaining <= 40 ? Palette.yellow : Palette.claude)
    }
}

// MARK: History

private struct HistoryPanel: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var store: HistoryStore
    @State private var query = ""
    @State private var onlyProject = true

    private var project: String? { state.selectedGroup?.projectPath ?? state.startProject }

    private var filtered: [HistorySession] {
        store.sessions.filter { entry in
            if onlyProject, let project, !belongs(entry.project, to: project) { return false }
            guard !query.isEmpty else { return true }
            return entry.firstPrompt.localizedCaseInsensitiveContains(query)
                || entry.lastPrompt.localizedCaseInsensitiveContains(query)
        }
    }

    private func belongs(_ path: String, to project: String) -> Bool {
        path.hasPrefix(project) || path.hasPrefix(project + "-worktrees")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("History").font(.system(size: 14, weight: .semibold))
                Spacer()
                IconButton(symbol: "arrow.clockwise", size: 11, help: "Reload") { store.reload() }
            }
            TextField("Search prompts", text: $query).textFieldStyle(.roundedBorder)
            if let project {
                Toggle("Only \(folderName(project))", isOn: $onlyProject)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 6)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(filtered) { entry in
                    HistoryRow(entry: entry, showProject: !onlyProject || project == nil)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .overlay {
            if filtered.isEmpty && !store.loading {
                Text("Nothing here").font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
        }
        .onAppear { store.reload() }
    }
}

private struct HistoryRow: View {
    @EnvironmentObject private var state: AppState
    let entry: HistorySession
    let showProject: Bool
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.firstPrompt).font(.system(size: 12)).lineLimit(2)
                .foregroundStyle(entry.hasTranscript ? Palette.fg : Palette.muted)
            HStack(spacing: 4) {
                if showProject {
                    Text(folderName(entry.project)).lineLimit(1)
                    Text("·")
                }
                Text(entry.lastAt, format: .relative(presentation: .named))
                Text("· \(entry.count)")
                Spacer()
                if hover && entry.hasTranscript {
                    Text("Resume ↩").foregroundStyle(Palette.fg)
                } else if !entry.hasTranscript {
                    Text("no transcript").foregroundStyle(Palette.yellow.opacity(0.7))
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Palette.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { if entry.hasTranscript { state.resume(entry) } }
        .help(entry.hasTranscript ? "Click to resume\n\n\(entry.lastPrompt)" : "No transcript was saved for this session, it cannot be resumed")
        .contextMenu {
            Button("Resume") { state.resume(entry) }.disabled(!entry.hasTranscript)
            Button("Copy session id") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.id, forType: .string)
            }
        }
    }
}

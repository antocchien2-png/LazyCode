import Foundation

private struct HistoryLine: Decodable {
    let display: String?
    let timestamp: Double?
    let project: String?
    let sessionId: String?
}

struct HistorySession: Identifiable {
    let id: String
    let project: String
    var firstPrompt: String
    var lastPrompt: String
    var firstAt: Date
    var lastAt: Date
    var count: Int
    var hasTranscript: Bool
}

/// Prompts from ~/.claude/history.jsonl grouped into Claude sessions.
final class HistoryStore: ObservableObject {
    @Published private(set) var sessions: [HistorySession] = []
    @Published private(set) var loading = false

    func reload() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.load()
            DispatchQueue.main.async {
                self.sessions = result
                self.loading = false
            }
        }
    }

    private static func load() -> [HistorySession] {
        let home = URL(fileURLWithPath: Shell.home)
        let file = home.appendingPathComponent(".claude/history.jsonl")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let transcripts = transcriptIDs(home.appendingPathComponent(".claude/projects"))
        let decoder = JSONDecoder()
        var byID: [String: HistorySession] = [:]
        for line in text.split(separator: "\n") {
            guard let entry = try? decoder.decode(HistoryLine.self, from: Data(line.utf8)),
                  let id = entry.sessionId,
                  let display = entry.display?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !display.isEmpty else { continue }
            let at = Date(timeIntervalSince1970: (entry.timestamp ?? 0) / 1000)
            if var existing = byID[id] {
                existing.count += 1
                if at >= existing.lastAt { existing.lastAt = at; existing.lastPrompt = display }
                if at < existing.firstAt { existing.firstAt = at; existing.firstPrompt = display }
                byID[id] = existing
            } else {
                byID[id] = HistorySession(
                    id: id, project: entry.project ?? "", firstPrompt: display, lastPrompt: display,
                    firstAt: at, lastAt: at, count: 1, hasTranscript: transcripts.contains(id)
                )
            }
        }
        return byID.values.sorted { $0.lastAt > $1.lastAt }
    }

    private static func transcriptIDs(_ root: URL) -> Set<String> {
        let fm = FileManager.default
        var ids = Set<String>()
        guard let folders = try? fm.contentsOfDirectory(atPath: root.path) else { return ids }
        for folder in folders {
            guard let files = try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path) else { continue }
            for name in files where name.hasSuffix(".jsonl") {
                ids.insert(String(name.dropLast(".jsonl".count)))
            }
        }
        return ids
    }

    static func hasTranscript(_ id: String) -> Bool {
        transcriptIDs(URL(fileURLWithPath: Shell.home).appendingPathComponent(".claude/projects")).contains(id)
    }
}

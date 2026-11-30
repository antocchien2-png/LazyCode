import Foundation

struct LimitWindow: Codable, Equatable {
    let usedPercentage: Double
    /// Unix seconds.
    let resetsAt: Double
}

struct LimitCapture: Codable, Equatable {
    let observedAt: Double
    let fiveHour: LimitWindow?
    let sevenDay: LimitWindow?
}

// Shape of the JSON Claude Code pipes into a status-line command.
private struct StatusLineInput: Decodable {
    let rate_limits: StatusLineRateLimits?
}

private struct StatusLineRateLimits: Decodable {
    let five_hour: StatusLineWindow?
    let seven_day: StatusLineWindow?
}

private struct StatusLineWindow: Decodable {
    let used_percentage: Double?
    let resets_at: Double?

    var window: LimitWindow? {
        guard let used_percentage, let resets_at, used_percentage >= 0, resets_at > 0 else { return nil }
        return LimitWindow(usedPercentage: used_percentage, resetsAt: resets_at)
    }
}

private struct ClaudeUserSettings: Decodable {
    let statusLine: ClaudeStatusLine?
}

private struct ClaudeStatusLine: Codable {
    let type: String?
    let command: String?
    let padding: Int?
}

private struct ClaudeSettingsOverride: Encodable {
    let statusLine: ClaudeStatusLine
}

enum AppPaths {
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // LAZYCODE_STATE_DIR lets a test instance run beside the real one.
        let url = ProcessInfo.processInfo.environment["LAZYCODE_STATE_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? base.appendingPathComponent("LazyCode", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    /// Always the real file: the status-line hook runs without the test variable.
    static let limits = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LazyCode/claude-limits.json")
    static let state = support.appendingPathComponent("state.json")
}

/// Runs as `LazyCode --lazy-statusline '<original command>'` inside Claude Code.
enum StatusLineCapture {
    static func run(original: String) {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        var delegate: Process?
        if !original.isEmpty {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", original]
            let pipe = Pipe()
            process.standardInput = pipe
            if (try? process.run()) != nil {
                try? pipe.fileHandleForWriting.write(contentsOf: input)
                try? pipe.fileHandleForWriting.close()
                delegate = process
            }
        }
        save(input)
        delegate?.waitUntilExit()
    }

    private static func save(_ data: Data) {
        guard let parsed = try? JSONDecoder().decode(StatusLineInput.self, from: data),
              let limits = parsed.rate_limits else { return }
        let capture = LimitCapture(
            observedAt: Date().timeIntervalSince1970,
            fiveHour: limits.five_hour?.window,
            sevenDay: limits.seven_day?.window
        )
        guard capture.fiveHour != nil || capture.sevenDay != nil,
              let encoded = try? JSONEncoder().encode(capture) else { return }
        try? encoded.write(to: AppPaths.limits, options: .atomic)
    }
}

final class LimitsStore: ObservableObject {
    @Published private(set) var capture: LimitCapture?
    private var timer: Timer?

    init() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reload() }
    }

    /// Allowance left in a window (Deck shows remaining, not used); nil once it has reset.
    static func remaining(_ window: LimitWindow?, now: Date = Date()) -> Double? {
        guard let window else { return nil }
        if Date(timeIntervalSince1970: window.resetsAt) <= now { return 100 }
        return max(0, 100 - window.usedPercentage)
    }

    /// Footer text: the tighter of the two windows, e.g. "55% · 7d".
    var summary: String {
        guard let capture else { return "—" }
        let five = Self.remaining(capture.fiveHour)
        let seven = Self.remaining(capture.sevenDay)
        switch (five, seven) {
        case let (f?, s?): return s < f ? "\(Int(s.rounded()))% · 7d" : "\(Int(f.rounded()))% · 5h"
        case let (f?, nil): return "\(Int(f.rounded()))% · 5h"
        case let (nil, s?): return "\(Int(s.rounded()))% · 7d"
        default: return "—"
        }
    }

    func reload() {
        guard let data = try? Data(contentsOf: AppPaths.limits),
              let value = try? JSONDecoder().decode(LimitCapture.self, from: data) else { return }
        if value != capture { capture = value }
    }

    /// The user's own status line, unwrapped from SpaceVibe Deck's wrapper if present.
    static func originalStatusLine() -> String {
        let url = URL(fileURLWithPath: Shell.home).appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: url),
              let settings = try? JSONDecoder().decode(ClaudeUserSettings.self, from: data),
              let command = settings.statusLine?.command else { return "" }
        if command.contains("SpaceVibe"),
           let range = command.range(of: #"else sh -c '(.+)'; fi"#, options: .regularExpression) {
            let inner = command[range]
                .replacingOccurrences(of: "else sh -c '", with: "")
                .replacingOccurrences(of: "'; fi", with: "")
            return inner
        }
        return command
    }

    /// `--settings` JSON for Claude sessions started here: only the status line is swapped,
    /// the user's global settings file is never touched.
    static func claudeSettingsJSON() -> String {
        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let original = originalStatusLine()
        var command = Shell.quote(exe) + " --lazy-statusline"
        if !original.isEmpty { command += " " + Shell.quote(original) }
        let override = ClaudeSettingsOverride(statusLine: ClaudeStatusLine(type: "command", command: command, padding: nil))
        guard let data = try? JSONEncoder().encode(override) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

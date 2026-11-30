import Foundation

struct ShellResult {
    let status: Int32
    let output: String
    let error: String
    var ok: Bool { status == 0 }
}

enum Shell {
    /// The user's login shell (Finder-launched apps often have no $SHELL).
    static let userShell: String = {
        if let shell = ProcessInfo.processInfo.environment["SHELL"], !shell.isEmpty { return shell }
        if let entry = getpwuid(getuid()), let raw = entry.pointee.pw_shell {
            return String(cString: raw)
        }
        return "/bin/zsh"
    }()

    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @discardableResult
    static func run(_ executable: String, _ args: [String], cwd: String? = nil) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return ShellResult(status: -1, output: "", error: error.localizedDescription)
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ShellResult(
            status: process.terminationStatus,
            output: String(decoding: outData, as: UTF8.self),
            error: String(decoding: errData, as: UTF8.self)
        )
    }

    /// Which of these commands exist in the user's interactive login shell
    /// (so PATH from .zshrc, nvm, shell functions etc. all count).
    static func installed(_ names: [String]) -> Set<String> {
        guard !names.isEmpty else { return [] }
        let list = names.map(quote).joined(separator: " ")
        let script = "for n in \(list); do command -v \"$n\" >/dev/null 2>&1 && echo \"__LAZY__$n\"; done"
        let result = run(userShell, ["-l", "-i", "-c", script])
        var found = Set<String>()
        for line in result.output.split(separator: "\n") where line.hasPrefix("__LAZY__") {
            found.insert(String(line.dropFirst("__LAZY__".count)))
        }
        return found
    }

    /// Environment for terminal panes. Variables a parent Claude Code / Electron
    /// host leaves behind are dropped so every session behaves like a fresh Terminal.app one.
    static func terminalEnvironment() -> [String] {
        var env = ProcessInfo.processInfo.environment
        for key in env.keys where key == "CLAUDECODE" || key.hasPrefix("CLAUDE_CODE_") || key.hasPrefix("ELECTRON_") {
            env[key] = nil
        }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "LazyCode"
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        if env["HOME"] == nil { env["HOME"] = home }
        if env["SHELL"] == nil { env["SHELL"] = userShell }
        return env.map { "\($0.key)=\($0.value)" }
    }

    static func displayPath(_ path: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

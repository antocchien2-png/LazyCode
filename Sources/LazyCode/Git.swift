import Foundation

struct Worktree: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let branch: String
    let isMain: Bool
}

enum GitError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

enum Git {
    static let git = "/usr/bin/git"

    static func isRepo(_ path: String) -> Bool {
        Shell.run(git, ["-C", path, "rev-parse", "--is-inside-work-tree"]).ok
    }

    static func branch(_ path: String) -> String? {
        let result = Shell.run(git, ["-C", path, "rev-parse", "--abbrev-ref", "HEAD"])
        let name = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.ok && !name.isEmpty ? name : nil
    }

    static func worktrees(_ project: String) -> [Worktree] {
        let result = Shell.run(git, ["-C", project, "worktree", "list", "--porcelain"])
        guard result.ok else { return [] }
        var list: [Worktree] = []
        var path: String?
        var branch = "detached"
        func flush() {
            if let path { list.append(Worktree(path: path, branch: branch, isMain: list.isEmpty)) }
            path = nil
            branch = "detached"
        }
        for line in result.output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("worktree ") {
                flush()
                path = String(line.dropFirst("worktree ".count))
            } else if line.hasPrefix("branch ") {
                branch = String(line.dropFirst("branch ".count)).replacingOccurrences(of: "refs/heads/", with: "")
            } else if line == "bare" {
                path = nil
            }
        }
        flush()
        return list
    }

    static func localBranches(_ project: String) -> [String] {
        let result = Shell.run(git, ["-C", project, "for-each-ref", "--format=%(refname:short)", "refs/heads"])
        return result.output.split(separator: "\n").map(String.init)
    }

    /// New worktree beside the project: <parent>/<project>-worktrees/<branch>.
    static func addWorktree(project: String, branch: String) throws -> String {
        let projectURL = URL(fileURLWithPath: project)
        let folder = branch.replacingOccurrences(of: "/", with: "-")
        let dest = projectURL.deletingLastPathComponent()
            .appendingPathComponent(projectURL.lastPathComponent + "-worktrees")
            .appendingPathComponent(folder).path
        let exists = localBranches(project).contains(branch)
        let args = exists
            ? ["-C", project, "worktree", "add", dest, branch]
            : ["-C", project, "worktree", "add", "-b", branch, dest]
        let result = Shell.run(git, args)
        guard result.ok else { throw GitError.failed(result.error.isEmpty ? result.output : result.error) }
        return dest
    }

    static func removeWorktree(project: String, path: String) throws {
        let result = Shell.run(git, ["-C", project, "worktree", "remove", path])
        guard result.ok else { throw GitError.failed(result.error.isEmpty ? result.output : result.error) }
    }
}

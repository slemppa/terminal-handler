import Foundation

public struct GitInfo: Sendable, Equatable {
    public var repoName: String
    public var branch: String

    /// Finds the enclosing repo by reading `.git` directly (no `git` process),
    /// so it is cheap enough to run on every poll.
    public static func resolve(cwd: String) -> GitInfo? {
        guard let (root, gitDir) = locate(cwd: cwd), let branch = readBranch(gitDir) else { return nil }
        return GitInfo(repoName: root.lastPathComponent, branch: branch)
    }

    /// The enclosing repo's working tree and git directory.
    static func locate(cwd: String) -> (root: URL, gitDir: URL)? {
        let fm = FileManager.default
        var dir = URL(filePath: cwd, directoryHint: .isDirectory).standardizedFileURL
        while true {
            let dotGit = dir.appending(path: ".git")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dotGit.path, isDirectory: &isDir) {
                let gitDir = isDir.boolValue ? dotGit : worktreeGitDir(dotGit, relativeTo: dir)
                return gitDir.map { (dir, $0) }
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { return nil }
            dir = parent
        }
    }

    /// A worktree or submodule has a `.git` file: `gitdir: <path>`.
    private static func worktreeGitDir(_ file: URL, relativeTo base: URL) -> URL? {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let line = text.split(separator: "\n").first, line.hasPrefix("gitdir:") else { return nil }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return path.hasPrefix("/") ? URL(filePath: path) : base.appending(path: path)
    }

    private static func readBranch(_ gitDir: URL) -> String? {
        guard let head = try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8) else { return nil }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: refs/heads/") { return String(trimmed.dropFirst("ref: refs/heads/".count)) }
        if trimmed.hasPrefix("ref: ") { return String(trimmed.dropFirst(5)) }
        return String(trimmed.prefix(7))
    }
}

/// Where a repo stands: its branch and the commit checked out. A held
/// question remembers this, and an answer counts only while it still holds.
public struct RepoState: Sendable, Equatable {
    public var branch: String
    /// nil when the ref cannot be read (e.g. an unborn branch).
    public var commit: String?

    public init(branch: String, commit: String?) {
        self.branch = branch
        self.commit = commit
    }

    public static func read(cwd: String) -> RepoState? {
        guard let (_, gitDir) = GitInfo.locate(cwd: cwd),
              let head = try? String(contentsOf: gitDir.appending(path: "HEAD"), encoding: .utf8) else { return nil }
        let line = head.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("ref: ") else { return RepoState(branch: String(line.prefix(7)), commit: line) }
        let ref = String(line.dropFirst(5))
        let branch = ref.hasPrefix("refs/heads/") ? String(ref.dropFirst("refs/heads/".count)) : ref
        return RepoState(branch: branch, commit: commit(ref: ref, gitDir: gitDir))
    }

    /// Loose ref first, then packed-refs, in the worktree's own git dir and
    /// in the shared one (`commondir`).
    static func commit(ref: String, gitDir: URL) -> String? {
        var dirs = [gitDir]
        if let common = try? String(contentsOf: gitDir.appending(path: "commondir"), encoding: .utf8) {
            let path = common.trimmingCharacters(in: .whitespacesAndNewlines)
            dirs.append(path.hasPrefix("/") ? URL(filePath: path) : gitDir.appending(path: path).standardizedFileURL)
        }
        for dir in dirs {
            if let loose = try? String(contentsOf: dir.appending(path: ref), encoding: .utf8) {
                let sha = loose.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sha.isEmpty { return sha }
            }
        }
        for dir in dirs {
            guard let packed = try? String(contentsOf: dir.appending(path: "packed-refs"), encoding: .utf8) else { continue }
            for line in packed.split(separator: "\n") where line.hasSuffix(" " + ref) {
                return String(line.split(separator: " ")[0])
            }
        }
        return nil
    }
}

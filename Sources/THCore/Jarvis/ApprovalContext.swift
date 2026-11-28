import Foundation

/// What an approval on the phone needs to show, since the Mac's screen is
/// not in view: the folder, the change itself and where it connects.
public struct ApprovalContext: Sendable, Equatable {
    public struct DiffLine: Sendable, Equatable {
        public enum Op: String, Sendable { case context = " ", removed = "-", added = "+" }
        public var op: Op
        public var text: String

        public init(_ op: Op, _ text: String) {
            self.op = op
            self.text = text
        }
    }

    public var cwd: String?
    public var diff: [DiffLine]
    /// Lines were left out to keep the card short.
    public var diffTruncated: Bool
    public var hosts: [String]

    public init(cwd: String? = nil, diff: [DiffLine] = [], diffTruncated: Bool = false, hosts: [String] = []) {
        self.cwd = cwd
        self.diff = diff
        self.diffTruncated = diffTruncated
        self.hosts = hosts
    }

    public static let maxLines = 40
    static let maxLineLength = 200
    static let contextLines = 2

    public static func make(tool: String, input: JSONValue, cwd: String?) -> ApprovalContext {
        var lines: [DiffLine] = []
        switch tool {
        case "Edit":
            lines = compactDiff(old: input["old_string"]?.string ?? "", new: input["new_string"]?.string ?? "")
        case "MultiEdit":
            for (i, edit) in (input["edits"]?.array ?? []).enumerated() {
                if i > 0 { lines.append(DiffLine(.context, "…")) }
                lines += compactDiff(old: edit["old_string"]?.string ?? "", new: edit["new_string"]?.string ?? "")
            }
        case "Write":
            lines = split(input["content"]?.string ?? "").map { DiffLine(.added, $0) }
        case "NotebookEdit":
            lines = split(input["new_source"]?.string ?? "").map { DiffLine(.added, $0) }
        default:
            break
        }
        let truncated = lines.count > maxLines
        let shown = lines.prefix(maxLines).map { line in
            DiffLine(line.op, line.text.count > maxLineLength ? String(line.text.prefix(maxLineLength - 1)) + "…" : line.text)
        }
        return ApprovalContext(cwd: cwd, diff: Array(shown), diffTruncated: truncated, hosts: hosts(tool: tool, input: input))
    }

    /// Only the changed lines, with a little unchanged context around them.
    static func compactDiff(old: String, new: String) -> [DiffLine] {
        let a = split(old), b = split(new)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        var out: [DiffLine] = []
        out += a[max(0, prefix - contextLines)..<prefix].map { DiffLine(.context, $0) }
        out += a[prefix..<(a.count - suffix)].map { DiffLine(.removed, $0) }
        out += b[prefix..<(b.count - suffix)].map { DiffLine(.added, $0) }
        out += a[(a.count - suffix)..<min(a.count, a.count - suffix + contextLines)].map { DiffLine(.context, $0) }
        return out
    }

    static func split(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// Hosts the tool will reach: WebFetch's URL, and any URL or
    /// `user@host` in a shell command (curl, ssh, scp, git push …).
    static func hosts(tool: String, input: JSONValue) -> [String] {
        var found: [String] = []
        func add(_ host: String) {
            let host = host.lowercased()
            if !host.isEmpty, !found.contains(host) { found.append(host) }
        }
        switch tool {
        case "WebFetch":
            if let host = input["url"]?.string.flatMap({ URL(string: $0)?.host() }) { add(host) }
        case "Bash":
            let command = input["command"]?.string ?? ""
            for match in command.matches(of: /[a-zA-Z][a-zA-Z0-9+.-]*:\/\/(?:[^\/\s'"@]*@)?([^\/\s'":?#]+)/) {
                add(String(match.1))
            }
            for match in command.matches(of: /(?:^|\s)[A-Za-z0-9._-]+@([A-Za-z0-9.-]+\.[A-Za-z]{2,}|[A-Za-z0-9-]+)(?=[:\s]|$)/) {
                add(String(match.1))
            }
        default:
            break
        }
        return found
    }
}

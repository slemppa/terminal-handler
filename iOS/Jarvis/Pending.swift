import Foundation
import Observation
import SwiftUI

// MARK: - Model

/// One question a Claude session on the Mac waits on (`/jarvis/pending`).
struct PendingItem: Decodable, Identifiable, Equatable {
    struct Option: Decodable, Equatable, Hashable {
        var label: String
        var description: String
    }

    struct Question: Decodable, Equatable {
        var question: String
        var header: String
        var multiSelect: Bool
        var options: [Option]

        enum CodingKeys: String, CodingKey {
            case question, header, options
            case multiSelect = "multi_select"
        }
    }

    var id: String
    var repo: String
    var branch: String?
    var kind: String
    var tool: String?
    var detail: String?
    var description: String?
    var questions: [Question]?
    var ageSeconds: Int
    var cwd: String?
    var diff: [DiffLine]?
    var diffTruncated: Bool?
    var hosts: [String]?
    var commit: String?

    struct DiffLine: Decodable, Equatable, Hashable {
        var op: String
        var text: String
    }

    enum CodingKeys: String, CodingKey {
        case id, repo, branch, kind, tool, detail, description, questions, cwd, diff, hosts, commit
        case ageSeconds = "age_seconds"
        case diffTruncated = "diff_truncated"
    }

    /// The folder with the home directory shortened, e.g. ~/Code/ihmi.
    var shortCwd: String? {
        guard let cwd else { return nil }
        let parts = cwd.split(separator: "/")
        if parts.count >= 2, parts[0] == "Users" { return "~/" + parts.dropFirst(2).joined(separator: "/") }
        return cwd
    }

    var isPermission: Bool { kind == "permission" }
}

struct PendingList: Decodable {
    var version: Int
    var pending: [PendingItem]
}

// MARK: - Watcher

/// Keeps the list fresh while the app is open: each request waits on the
/// Mac until the list changes (or 25 s), then asks again.
@MainActor
@Observable
final class PendingWatcher {
    private(set) var items: [PendingItem] = []
    /// Why the last answer did not go through (e.g. the repo moved).
    /// Connection trouble while polling is not shown: the loop retries.
    var notice: String?
    /// Ids answered on the phone, hidden until the Mac drops them.
    private(set) var answering: Set<String> = []

    private var version: Int?
    private var loop: Task<Void, Never>?

    var visible: [PendingItem] { items.filter { !answering.contains($0.id) } }

    func start() {
        guard loop == nil else { return }
        loop = Task { await run() }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        version = nil
    }

    func answer(_ item: PendingItem, choice: String) {
        send(item, body: ["id": item.id, "choice": choice])
    }

    func answer(_ item: PendingItem, answers: [String: String]) {
        send(item, body: ["id": item.id, "answers": answers])
    }

    private func send(_ item: PendingItem, body: [String: Any]) {
        guard let client = Settings.client else { return }
        answering.insert(item.id)
        notice = nil
        Task {
            do {
                try await client.answerPending(body)
            } catch RemoteError.http(404, _) {
                // Already answered on the Mac or in the terminal.
            } catch {
                answering.remove(item.id)
                notice = error.localizedDescription
            }
        }
    }

    private func run() async {
        while !Task.isCancelled {
            guard let client = Settings.client else {
                try? await Task.sleep(for: .seconds(3))
                continue
            }
            do {
                let list = try await client.pending(after: version)
                version = list.version
                items = list.pending
                answering.formIntersection(Set(list.pending.map(\.id)))
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                // An old Mac without this route, or no connection: try again later.
                version = nil
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

// MARK: - Views

/// "Odottaa sinua": every question on the Mac, newest last.
struct PendingSection: View {
    @Environment(PendingWatcher.self) private var watcher

    var body: some View {
        // One container, so the modifiers below apply once and not per child.
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s3) { content }
            // Answered cards leave at once (optimistic); the list closes up on a spring.
            .animation(Mak8rBrand.Motion.spring, value: watcher.visible.map(\.id))
            .animation(Mak8rBrand.Motion.spring, value: watcher.notice)
            .sensoryFeedback(.success, trigger: watcher.answering.count) { old, new in new > old }
            .sensoryFeedback(.error, trigger: watcher.notice) { _, new in new != nil }
    }

    @ViewBuilder private var content: some View {
        let items = watcher.visible
        if let notice = watcher.notice {
            Button { watcher.notice = nil } label: {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(Mak8rBrand.sans(15, weight: .semibold))
                    .foregroundStyle(Mak8rBrand.warning)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Mak8rBrand.Space.s3)
                    .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous).strokeBorder(Mak8rBrand.warning))
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Napauta piilottaaksesi")
            .transition(.opacity)
        }
        if !items.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: Mak8rBrand.Space.s3) {
                    // Label style: Geist Mono, upper case, open tracking.
                    Text(items.count == 1 ? "Odottaa sinua" : "Odottaa sinua · \(items.count)")
                        .textCase(.uppercase)
                        .font(Mak8rBrand.mono(12, weight: .medium))
                        .tracking(0.72)
                        .foregroundStyle(Mak8rBrand.warning)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(items) { PendingCard(item: $0) }
                }
            }
            .frame(maxHeight: 420)
            .sensoryFeedback(.warning, trigger: items.count) { old, new in new > old }
        }
    }
}

struct PendingCard: View {
    @Environment(PendingWatcher.self) private var watcher
    let item: PendingItem
    /// Chosen labels per question, for questions answered in several parts.
    @State private var picked: [String: Set<String>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s3) {
            HStack(spacing: Mak8rBrand.Space.s2) {
                Text(item.repo).font(Mak8rBrand.sans(15, weight: .semibold))
                if let branch = item.branch {
                    Text(branch).font(Mak8rBrand.mono(12)).foregroundStyle(Mak8rBrand.muted)
                }
                if let commit = item.commit {
                    Text(commit).font(Mak8rBrand.mono(12)).foregroundStyle(Mak8rBrand.faint)
                }
                Spacer()
                Text(Self.age(item.ageSeconds)).font(Mak8rBrand.sans(13)).foregroundStyle(Mak8rBrand.muted)
            }
            if let cwd = item.shortCwd {
                Label(cwd, systemImage: "folder")
                    .font(Mak8rBrand.mono(12))
                    .foregroundStyle(Mak8rBrand.muted)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            if item.isPermission { permission } else { questions }
        }
        .padding(Mak8rBrand.Space.s4)
        .foregroundStyle(Mak8rBrand.ink)
        .background(Mak8rBrand.surface, in: .rect(cornerRadius: Mak8rBrand.Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.md, style: .continuous).strokeBorder(Mak8rBrand.line))
    }

    @ViewBuilder private var permission: some View {
        if let description = item.description {
            Text(description).font(Mak8rBrand.sans(17, weight: .semibold))
        }
        Text(item.detail ?? item.tool ?? "")
            .font(Mak8rBrand.mono(13))
            .foregroundStyle(Mak8rBrand.ink)
            .lineLimit(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Mak8rBrand.Space.s3)
            .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
        if let diff = item.diff, !diff.isEmpty { DiffView(lines: diff, truncated: item.diffTruncated ?? false) }
        if let hosts = item.hosts, !hosts.isEmpty {
            Label("Yhdistää: " + hosts.joined(separator: ", "), systemImage: "network")
                .font(Mak8rBrand.sans(13, weight: .semibold))
                .foregroundStyle(Mak8rBrand.warning)
        }
        HStack(spacing: Mak8rBrand.Space.s3) {
            choiceButton("Kiellä", kind: .destructive) { watcher.answer(item, choice: "Kiellä") }
            choiceButton("Salli", kind: .primary) { watcher.answer(item, choice: "Salli") }
        }
    }

    @ViewBuilder private var questions: some View {
        let list = item.questions ?? []
        ForEach(list, id: \.question) { q in
            VStack(alignment: .leading, spacing: Mak8rBrand.Space.s2) {
                Text(q.question).font(Mak8rBrand.sans(17, weight: .semibold))
                if q.multiSelect { Text("Valitse yksi tai useampi").font(Mak8rBrand.sans(13)).foregroundStyle(Mak8rBrand.muted) }
                ForEach(q.options, id: \.self) { option in
                    let on = picked[q.question, default: []].contains(option.label)
                    Button { toggle(option.label, in: q, of: list) } label: {
                        VStack(alignment: .leading, spacing: Mak8rBrand.Space.s1) {
                            Text(option.label).font(Mak8rBrand.sans(15, weight: .medium))
                            if !option.description.isEmpty {
                                Text(option.description).font(Mak8rBrand.sans(13)).foregroundStyle(Mak8rBrand.muted).multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, Mak8rBrand.Space.s3)
                        .padding(.vertical, Mak8rBrand.Space.s2)
                        .background(on ? Mak8rBrand.tintSoft : Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous).strokeBorder(on ? Mak8rBrand.tint : Mak8rBrand.line))
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
        }
        if needsSendButton(list) {
            choiceButton("Lähetä", kind: .primary) { submit(list) }
                .disabled(!complete(list))
        }
    }

    private func choiceButton(_ title: String, kind: Mak8rButtonStyle.Kind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(Mak8rButtonStyle(kind))
    }

    /// One single-choice question is sent on the tap; anything more needs "Lähetä".
    private func needsSendButton(_ list: [PendingItem.Question]) -> Bool {
        list.count > 1 || list.contains(where: \.multiSelect)
    }

    private func toggle(_ label: String, in q: PendingItem.Question, of list: [PendingItem.Question]) {
        if !needsSendButton(list) {
            watcher.answer(item, choice: label)
            return
        }
        var set = picked[q.question, default: []]
        if q.multiSelect {
            if set.contains(label) { set.remove(label) } else { set.insert(label) }
        } else {
            set = [label]
        }
        picked[q.question] = set
    }

    private func complete(_ list: [PendingItem.Question]) -> Bool {
        list.allSatisfy { !(picked[$0.question] ?? []).isEmpty }
    }

    private func submit(_ list: [PendingItem.Question]) {
        var answers: [String: String] = [:]
        for q in list {
            // Keep the options' own order.
            let chosen = q.options.map(\.label).filter { picked[q.question, default: []].contains($0) }
            answers[q.question] = chosen.joined(separator: ", ")
        }
        watcher.answer(item, answers: answers)
    }

    private static func age(_ seconds: Int) -> String {
        seconds < 60 ? "juuri nyt" : seconds < 3600 ? "\(seconds / 60) min sitten" : "\(seconds / 3600) h sitten"
    }
}

/// The change an Edit or Write would make: removed lines red, added green.
struct DiffView: View {
    let lines: [PendingItem.DiffLine]
    let truncated: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text("\(line.op) \(line.text)")
                        .font(Mak8rBrand.mono(12))
                        .foregroundStyle(line.op == "+" ? Mak8rBrand.success : line.op == "-" ? Mak8rBrand.danger : Mak8rBrand.muted)
                        .padding(.horizontal, Mak8rBrand.Space.s2)
                        .frame(minWidth: 0, alignment: .leading)
                        .background(line.op == "+" ? Mak8rBrand.success.opacity(0.12) : line.op == "-" ? Mak8rBrand.danger.opacity(0.12) : .clear)
                }
                if truncated {
                    Text("… lisää rivejä Macilla").font(Mak8rBrand.sans(13)).foregroundStyle(Mak8rBrand.muted).padding(.horizontal, Mak8rBrand.Space.s2)
                }
            }
            .padding(.vertical, Mak8rBrand.Space.s2)
        }
        .frame(maxHeight: 260)
        .background(Mak8rBrand.alt, in: .rect(cornerRadius: Mak8rBrand.Radius.sm, style: .continuous))
    }
}

/// On the screen view: a pill that opens the list.
struct PendingPill: View {
    @Environment(PendingWatcher.self) private var watcher
    @State private var open = false

    var body: some View {
        let count = watcher.visible.count
        if count > 0 {
            Button { open = true } label: {
                Label("\(count)", systemImage: "exclamationmark.bubble.fill")
                    .font(Mak8rBrand.sans(15, weight: .semibold))
                    .padding(.horizontal, Mak8rBrand.Space.s3)
                    .frame(height: 36)
                    .background(Capsule().fill(Mak8rBrand.warning))
                    .foregroundStyle(Mak8rBrand.onInk)
                    .frame(height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Odottaa sinua: \(count)")
            .sensoryFeedback(.warning, trigger: count) { old, new in new > old }
            .sheet(isPresented: $open) {
                ScrollView { PendingSection().padding(Mak8rBrand.Space.s4) }
                    .environment(watcher)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(Mak8rBrand.bg)
                    .onChange(of: count) { _, new in if new == 0 { open = false } }
            }
        }
    }
}

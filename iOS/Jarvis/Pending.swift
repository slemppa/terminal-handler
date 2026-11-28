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

    enum CodingKeys: String, CodingKey {
        case id, repo, branch, kind, tool, detail, description, questions
        case ageSeconds = "age_seconds"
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
    private(set) var error: String?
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
        error = nil
        Task {
            do {
                try await client.answerPending(body)
            } catch RemoteError.http(404, _) {
                // Already answered on the Mac or in the terminal.
            } catch {
                answering.remove(item.id)
                self.error = error.localizedDescription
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
                error = nil
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                // An old Mac without this route, or no connection: try again later.
                self.error = (error as? URLError).map { _ in "Mac ei vastaa." } ?? error.localizedDescription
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
        let items = watcher.visible
        if !items.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(items.count == 1 ? "Odottaa sinua" : "Odottaa sinua · \(items.count)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(item.repo).font(.system(size: 15, weight: .bold))
                if let branch = item.branch {
                    Text(branch).font(.system(size: 13, design: .monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(Self.age(item.ageSeconds)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if item.isPermission { permission } else { questions }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.08)))
    }

    @ViewBuilder private var permission: some View {
        if let description = item.description {
            Text(description).font(.system(size: 16, weight: .semibold))
        }
        Text(item.detail ?? item.tool ?? "")
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(.white.opacity(0.8))
            .lineLimit(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.4)))
        HStack(spacing: 10) {
            choiceButton("Kiellä", tint: .red) { watcher.answer(item, choice: "Kiellä") }
            choiceButton("Salli", tint: .green) { watcher.answer(item, choice: "Salli") }
        }
    }

    @ViewBuilder private var questions: some View {
        let list = item.questions ?? []
        ForEach(list, id: \.question) { q in
            VStack(alignment: .leading, spacing: 8) {
                Text(q.question).font(.system(size: 16, weight: .semibold))
                if q.multiSelect { Text("Valitse yksi tai useampi").font(.system(size: 12)).foregroundStyle(.secondary) }
                ForEach(q.options, id: \.self) { option in
                    let on = picked[q.question, default: []].contains(option.label)
                    Button { toggle(option.label, in: q, of: list) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.label).font(.system(size: 15, weight: .semibold))
                            if !option.description.isEmpty {
                                Text(option.description).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? Color.orange.opacity(0.35) : Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if needsSendButton(list) {
            choiceButton("Lähetä", tint: .orange) { submit(list) }
                .disabled(!complete(list))
        }
    }

    private func choiceButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(tint)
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

/// On the screen view: a pill that opens the list.
struct PendingPill: View {
    @Environment(PendingWatcher.self) private var watcher
    @State private var open = false

    var body: some View {
        let count = watcher.visible.count
        if count > 0 {
            Button { open = true } label: {
                Label("\(count)", systemImage: "exclamationmark.bubble.fill")
                    .font(.system(size: 14, weight: .bold))
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.orange))
                    .foregroundStyle(.black)
            }
            .accessibilityLabel("Odottaa sinua: \(count)")
            .sensoryFeedback(.warning, trigger: count) { old, new in new > old }
            .sheet(isPresented: $open) {
                ScrollView { PendingSection().padding(16) }
                    .environment(watcher)
                    .presentationDetents([.medium, .large])
                    .presentationBackground(.black)
                    .onChange(of: count) { _, new in if new == 0 { open = false } }
            }
        }
    }
}

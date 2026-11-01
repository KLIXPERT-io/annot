import SwiftUI

/// Labels on a note in Triage; Rome carries them into the issue it becomes. Exact strings: "Bug" and "bug" are two
/// labels, so a typed one takes the spelling of a label the project already has. The rules are also in overlay.js.
enum Labels {
    static let maxCount = 20
    static let maxLength = 50

    /// Trimmed, at most 50 characters, without blanks or repeats, in the order given.
    static func clean(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        return labels.compactMap { raw in
            let s = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength)).trimmingCharacters(in: .whitespaces)
            return !s.isEmpty && seen.insert(s).inserted ? s : nil
        }
    }

    /// What was typed, split at commas, each in the spelling the project already uses.
    static func parse(_ typed: String, known: [String]) -> [String] {
        typed.split(separator: ",").map { part in
            let s = part.trimmingCharacters(in: .whitespacesAndNewlines)
            return known.first { $0.caseInsensitiveCompare(s) == .orderedSame } ?? s
        }
    }

    /// The project's labels for what's being typed, those starting with it first; the most used when nothing is typed.
    static func matches(_ q: String, in known: [String], excluding chosen: [String]) -> [String] {
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        let open = known.filter { !chosen.contains($0) }
        let starting = open.filter { q.isEmpty || $0.lowercased().hasPrefix(q) }
        let containing = open.filter { !starting.contains($0) && $0.lowercased().contains(q) }
        return Array((starting + containing).prefix(5))
    }
}

/// The labels of a new comment as chips, and a field for more: ↩ or a comma adds what's typed, ↑↓ with ↩ or Tab picks
/// from the list, ⌫ removes the last one. ↩ with nothing typed posts the comment, like in the title field.
struct LabelField: View {
    @Binding var labels: [String]
    @Binding var draft: String
    let known: [String] // the project's labels
    let onPost: () -> Void
    @State private var selected: Int? // nil until ↑↓: ↩ takes what's typed, which may be a new label
    @FocusState private var focused: Bool

    private var found: [String] { focused ? Labels.matches(draft, in: known, excluding: labels) : [] }
    private var highlighted: String? { selected.flatMap { found.indices.contains($0) ? found[$0] : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "tag").foregroundStyle(.secondary).padding(.top, 3)
                FlowLayout(spacing: 4) {
                    ForEach(labels, id: \.self) { chip($0) }
                    if labels.count < Labels.maxCount { field }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if !found.isEmpty { list }
        }
        .font(.system(size: 11))
    }

    private var field: some View {
        TextField(labels.isEmpty ? "Add a label" : "Add another", text: $draft)
            .textFieldStyle(.plain)
            .frame(width: 110)
            .padding(.vertical, 2)
            .focused($focused)
            .help("Labels in Triage, carried into the issue. ↩ or a comma adds one")
            .onSubmit(submit)
            .onChange(of: draft) {
                selected = nil
                if draft.contains(",") { commit() }
            }
            .onKeyPress(.downArrow) { move(1) }
            .onKeyPress(.upArrow) { move(-1) }
            .onKeyPress(.tab) {
                guard let pick = highlighted ?? (draft.isEmpty ? nil : found.first) else { return .ignored }
                add(pick)
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "\u{7F}\u{8}"), phases: .down) { _ in // the ⌫ key is U+007F, which .delete doesn't match
                guard draft.isEmpty, !labels.isEmpty else { return .ignored }
                labels.removeLast()
                return .handled
            }
    }

    private func chip(_ label: String) -> some View {
        HStack(spacing: 3) {
            Text(label).lineLimit(1).truncationMode(.middle)
            Button { labels.removeAll { $0 == label } } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Remove")
        }
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(Color.annotBlue.opacity(0.12)))
    }

    private var list: some View {
        VStack(spacing: 0) {
            Divider()
            ForEach(Array(found.enumerated()), id: \.element) { i, label in
                Button { add(label) } label: {
                    Text(label).font(.system(size: 12)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(i == selected ? Color.annotBlue.opacity(0.12) : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 4)
    }

    private func move(_ by: Int) -> KeyPress.Result {
        guard !found.isEmpty else { return .ignored }
        selected = selected.map { ($0 + by + found.count) % found.count } ?? (by > 0 ? 0 : found.count - 1)
        return .handled
    }

    private func submit() {
        if let highlighted { add(highlighted) }
        else if draft.trimmingCharacters(in: .whitespaces).isEmpty { onPost() }
        else { commit() }
    }

    private func commit() {
        labels = Labels.clean(labels + Labels.parse(draft, known: known))
        draft = ""
        focused = true
    }

    private func add(_ label: String) {
        labels = Labels.clean(labels + [label])
        draft = ""
        selected = nil
        focused = true
    }
}

/// Left to right, on as many lines as it takes.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, f) in zip(subviews, place(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) } // truncates
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            defer {
                x += size.width + spacing
                line = max(line, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

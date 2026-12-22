import SwiftUI

/// Definícióból a szó: előbb próbáld meg magadtól, a segítség fokozatos.
struct RecallCardView: View {
    let card: Card
    let onRated: (CardOutcome) -> Void

    @State private var answer = ""
    @State private var hintLevel = 0
    @State private var revealed = false
    @State private var match: AnswerMatch = .empty
    @State private var startedAt = Date()
    @State private var elapsedMs = 0
    @FocusState private var focused: Bool

    var body: some View {
        if let item = card.item {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SectionLabel(prompt(for: item))
                        .padding(.top, 24)

                    Text(item.definition)
                        .font(Theme.body(24))
                        .fixedSize(horizontal: false, vertical: true)

                    if hintLevel > 0 && !revealed {
                        hints(item)
                    }

                    if revealed {
                        result(item)
                        RatingBar(suggested: suggestedRating) { rating in
                            onRated(CardOutcome(rating: rating, durationMs: elapsedMs,
                                                hintLevel: hintLevel, answer: answer,
                                                points: points, maxPoints: Scoring.recallMax,
                                                hits: points > 0 ? 1 : 0, total: 1))
                        }
                    } else {
                        input(item)
                    }
                }
                .padding(Theme.padding)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                startedAt = Date()
                focused = true
            }
        } else {
            MissingItemView()
        }
    }

    // MARK: Bevitel

    private func input(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Írd be…", text: $answer)
                .font(Theme.word(28))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { reveal(item) }
            Divider()
            HStack {
                Button {
                    withAnimation { hintLevel += 1 }
                } label: {
                    Label("Segítség", systemImage: "lightbulb")
                }
                .disabled(hintLevel >= maxHint(item))

                Spacer()

                Button("Nem jut eszembe") {
                    answer = ""
                    reveal(item)
                }
                .foregroundStyle(.secondary)
            }
            .font(.subheadline)

            PrimaryButton(title: "Ellenőrzés",
                          disabled: answer.trimmingCharacters(in: .whitespaces).isEmpty) {
                reveal(item)
            }
            .padding(.top, 8)
        }
    }

    private func hints(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if hintLevel >= 1, let first = item.term.first {
                hintRow("Kezdőbetű", String(first).uppercased())
            }
            if hintLevel >= 2 {
                hintRow("Hossz", "\(TextTools.syllableCount(item.term)) szótag, \(item.term.count) betű")
            }
            if hintLevel >= 3, let synonym = item.synonyms.first {
                hintRow("Rokon értelmű", synonym)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.yellow.opacity(0.12)))
    }

    private func hintRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.footnote).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            Text(value).font(.body.weight(.medium))
        }
    }

    private func maxHint(_ item: Item) -> Int { item.synonyms.isEmpty ? 2 : 3 }

    private func prompt(for item: Item) -> String {
        switch item.kind {
        case .concept: return "Melyik fogalom ez?"
        case .expression: return "Melyik kifejezés ez?"
        default: return "Melyik szó illik ide?"
        }
    }

    private var points: Int { Scoring.recall(match: match, hints: hintLevel) }

    // MARK: Eredmény

    private func reveal(_ item: Item) {
        elapsedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        match = TextTools.match(answer: answer, expected: item.term)
        if match == .wrong && isSynonym(answer, of: item) {
            match = .synonym
        }
        focused = false
        withAnimation { revealed = true }
    }

    /// A válasz a keresett szó egyik rokon értelmű szava-e (saját lista vagy szinonimaszótár).
    private func isSynonym(_ answer: String, of item: Item) -> Bool {
        let candidates = item.synonyms
            + Thesaurus.shared.allSynonyms(for: item.term)
            + Thesaurus.shared.appearsIn(item.term)
        return candidates.contains { candidate in
            let result = TextTools.match(answer: answer, expected: Thesaurus.clean(candidate))
            return result == .exact || result == .close
        }
    }

    private func result(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: verdictIcon)
                    .foregroundStyle(verdictColor)
                Text(verdictText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(verdictColor)
                Spacer()
                PointsBadge(points: points, max: Scoring.recallMax)
            }

            Text(item.term)
                .font(Theme.word(38))

            if match == .synonym {
                Text("A te válaszod, „\(answer)” rokon értelmű – ezért jár részpont. A keresett szó:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if match == .wrong || match == .close {
                Text("A te válaszod: \(answer)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .strikethrough(match == .wrong)
            }

            if !item.synonyms.isEmpty {
                Text("≈ " + item.synonyms.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if !item.example.isEmpty {
                Text("„\(item.example)”")
                    .font(Theme.body(17).italic())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 8)
    }

    private var verdictIcon: String {
        switch match {
        case .exact: return "checkmark.circle.fill"
        case .close: return "exclamationmark.circle.fill"
        case .synonym: return "circle.lefthalf.filled"
        case .wrong, .empty: return "xmark.circle.fill"
        }
    }

    private var verdictColor: Color {
        switch match {
        case .exact: return .green
        case .close: return .orange
        case .synonym: return .blue
        case .wrong, .empty: return .red
        }
    }

    private var verdictText: String {
        switch match {
        case .exact: return "Eltaláltad"
        case .close: return "Majdnem – kis eltérés"
        case .synonym: return "Rokon értelmű szó"
        case .wrong: return "Nem ez volt"
        case .empty: return "A megoldás"
        }
    }

    private var suggestedRating: Rating {
        switch match {
        case .exact:
            if hintLevel >= 2 { return .hard }
            if hintLevel == 1 { return .good }
            return elapsedMs < 6_000 ? .easy : .good
        case .close, .synonym: return .hard
        case .wrong, .empty: return .again
        }
    }
}

struct MissingItemView: View {
    var onSkip: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "questionmark.folder").font(.largeTitle).foregroundStyle(.secondary)
            Text("Ez az elem már nem létezik.").foregroundStyle(.secondary)
            if let onSkip {
                Button("Tovább", action: onSkip).padding(.top, 8)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

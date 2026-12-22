import SwiftUI
import SwiftData

/// Hiányzó szó: egy mondatból ki van takarva a gyakorolt szó, alapalakban kell beírni.
struct ClozeCardView: View {
    let card: Card
    let onRated: (CardOutcome) -> Void
    /// Nem sikerült mondatot szerezni: a feladat helyett meghatározás jön (nem számít kihagyásnak).
    var onUnavailable: () -> Void = {}

    @Environment(\.modelContext) private var context

    @State private var cloze: ClozeSentence?
    @State private var loading = false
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
                    SectionLabel("Melyik szó hiányzik?")
                        .padding(.top, 24)

                    if loading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Mondat készül…").foregroundStyle(.secondary)
                        }
                    } else if let cloze {
                        sentence(cloze, item: item)

                        if hintLevel > 0 && !revealed {
                            hints(item)
                        }

                        if revealed {
                            result(item, cloze)
                            RatingBar(suggested: suggestedRating) { rating in
                                onRated(CardOutcome(rating: rating, durationMs: elapsedMs,
                                                    hintLevel: hintLevel, answer: answer,
                                                    points: points, maxPoints: Scoring.clozeMax,
                                                    hits: points > 0 ? 1 : 0, total: 1))
                            }
                        } else {
                            input(item, cloze)
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(Theme.padding)
            }
            .scrollDismissesKeyboard(.interactively)
            .task { await prepare(item) }
        } else {
            MissingItemView()
        }
    }

    // MARK: Előkészítés

    @MainActor
    private func prepare(_ item: Item) async {
        guard cloze == nil else { return }
        if let stored = Cloze.storedSentence(for: item) {
            show(stored)
            return
        }
        guard let client = try? AIClient.fromSettings() else {
            onUnavailable()
            return
        }
        loading = true
        let generated = try? await client.clozeSentence(for: item.term, definition: item.definition)
        loading = false
        guard let generated, let made = Cloze.make(term: item.term, sentence: generated) else {
            onUnavailable()
            return
        }
        item.plainSentence = generated
        try? context.save()
        show(made)
    }

    private func show(_ sentence: ClozeSentence) {
        cloze = sentence
        startedAt = Date()
        focused = true
    }

    // MARK: Mondat

    private func sentence(_ cloze: ClozeSentence, item: Item) -> some View {
        let gap: Text
        if revealed {
            gap = Text(cloze.gap)
                .foregroundColor(.accentColor)
                .bold()
        } else {
            gap = Text("_______").foregroundColor(.secondary)
        }
        return (Text(cloze.before) + gap + Text(cloze.after))
            .font(Theme.body(24))
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Bevitel

    private func input(_ item: Item, _ cloze: ClozeSentence) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Alapalakban…", text: $answer)
                .font(Theme.word(28))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { reveal(item, cloze) }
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
                    reveal(item, cloze)
                }
                .foregroundStyle(.secondary)
            }
            .font(.subheadline)

            PrimaryButton(title: "Ellenőrzés",
                          disabled: answer.trimmingCharacters(in: .whitespaces).isEmpty) {
                reveal(item, cloze)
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
                hintRow("Jelentés", item.definition)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.yellow.opacity(0.12)))
    }

    private func hintRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.footnote).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            Text(value).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func maxHint(_ item: Item) -> Int { item.definition.isEmpty ? 1 : 2 }

    private var points: Int { Scoring.recall(match: match, hints: hintLevel) }

    // MARK: Eredmény

    private func reveal(_ item: Item, _ cloze: ClozeSentence) {
        elapsedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        // Az alapalak és a mondatban szereplő ragozott alak is elfogadott.
        let base = TextTools.match(answer: answer, expected: item.term)
        let form = TextTools.match(answer: answer, expected: cloze.hiddenForm)
        if base == .exact || form == .exact {
            match = .exact
        } else if base == .close || form == .close {
            match = .close
        } else {
            match = base
        }
        focused = false
        withAnimation { revealed = true }
    }

    private func result(_ item: Item, _ cloze: ClozeSentence) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: match == .exact ? "checkmark.circle.fill"
                      : match == .close ? "exclamationmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(verdictColor)
                Text(verdictText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(verdictColor)
                Spacer()
                PointsBadge(points: points, max: Scoring.clozeMax)
            }

            Text(item.term)
                .font(Theme.word(38))

            if (match == .wrong || match == .close) && !answer.isEmpty {
                Text("A te válaszod: \(answer)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .strikethrough(match == .wrong)
            }

            if !item.definition.isEmpty {
                Text(item.definition)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 8)
    }

    private var verdictColor: Color {
        switch match {
        case .exact: return .green
        case .close: return .orange
        default: return .red
        }
    }

    private var verdictText: String {
        switch match {
        case .exact: return "Eltaláltad"
        case .close: return "Majdnem – kis eltérés"
        case .empty: return "A megoldás"
        default: return "Nem ez volt"
        }
    }

    private var suggestedRating: Rating {
        switch match {
        case .exact:
            if hintLevel >= 2 { return .hard }
            if hintLevel == 1 { return .good }
            return elapsedMs < 8_000 ? .easy : .good
        case .close, .synonym: return .hard
        case .wrong, .empty: return .again
        }
    }
}

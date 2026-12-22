import SwiftUI
import SwiftData

/// Mit jelent?: a szóhoz kell kiválasztani a jó jelentést 4 közül.
/// A rossz válaszok más elemek meghatározásai; elsőre 10 pont, másodikra 4.
struct MeaningCardView: View {
    let card: Card
    let onRated: (CardOutcome) -> Void
    /// Nincs elég másik meghatározás a rossz válaszokhoz: meghatározás jön helyette.
    var onUnavailable: () -> Void = {}

    @Query private var items: [Item]

    private struct Option: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let isCorrect: Bool
    }

    @State private var options: [Option] = []
    @State private var wrongPicks: Set<UUID> = []
    @State private var solved = false
    @State private var finished = false
    @State private var startedAt = Date()
    @State private var elapsedMs = 0

    var body: some View {
        if let item = card.item {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SectionLabel("Mit jelent?")
                        .padding(.top, 24)

                    Text(item.term)
                        .font(Theme.word(40))
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 12) {
                        ForEach(options) { option in
                            optionButton(option)
                        }
                    }

                    if finished {
                        result(item)
                        RatingBar(suggested: suggestedRating) { rating in
                            onRated(CardOutcome(rating: rating, durationMs: elapsedMs,
                                                hintLevel: wrongPicks.count, answer: solved ? item.definition : "",
                                                points: points, maxPoints: Scoring.meaningMax,
                                                hits: solved ? 1 : 0, total: 1))
                        }
                    }
                }
                .padding(Theme.padding)
            }
            .onAppear { prepare(item) }
        } else {
            MissingItemView()
        }
    }

    // MARK: Előkészítés

    private func prepare(_ item: Item) {
        guard options.isEmpty else { return }
        let own = TextTools.normalize(item.definition)
        // Más elemek meghatározásai; előbb az azonos fajtájúak, és a hasonló hosszúságúak.
        let others = items.filter { other in
            other.id != item.id && !other.definition.isEmpty && other.kind != .person
                && TextTools.normalize(other.definition) != own
                && TextTools.normalize(other.term) != TextTools.normalize(item.term)
        }
        let sameKind = others.filter { $0.kind == item.kind }.shuffled()
        let rest = others.filter { $0.kind != item.kind }.shuffled()
        let length = item.definition.count
        let pool = (sameKind + rest).prefix(12)
            .sorted { abs($0.definition.count - length) < abs($1.definition.count - length) }
        var seen = Set<String>()
        var distractors: [String] = []
        for other in pool {
            let key = TextTools.normalize(other.definition)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            distractors.append(other.definition)
            if distractors.count == SessionPlanner.meaningDistractors { break }
        }
        guard distractors.count == SessionPlanner.meaningDistractors, !item.definition.isEmpty else {
            onUnavailable()
            return
        }
        options = (distractors.map { Option(text: $0, isCorrect: false) }
                   + [Option(text: item.definition, isCorrect: true)]).shuffled()
        startedAt = Date()
    }

    // MARK: Választás

    private func optionButton(_ option: Option) -> some View {
        let picked = wrongPicks.contains(option.id)
        let showCorrect = finished && option.isCorrect
        return Button {
            pick(option)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: showCorrect ? "checkmark.circle.fill" : picked ? "xmark.circle.fill" : "circle")
                    .foregroundStyle(showCorrect ? Color.green : picked ? Color.red : Color.secondary)
                    .padding(.top, 2)
                Text(option.text)
                    .font(Theme.body(18))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(picked ? Color.secondary : Color.primary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(showCorrect ? Color.green.opacity(0.12)
                          : picked ? Color.red.opacity(0.08) : Color(.secondarySystemBackground))
            )
        }
        .buttonStyle(.plain)
        .disabled(finished || picked)
    }

    private func pick(_ option: Option) {
        guard !finished else { return }
        if option.isCorrect {
            solved = true
            finish()
        } else {
            withAnimation { _ = wrongPicks.insert(option.id) }
            // Két rossz tipp után megmutatjuk a megoldást.
            if wrongPicks.count >= 2 { finish() }
        }
    }

    private func finish() {
        elapsedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        withAnimation { finished = true }
    }

    private var points: Int { solved ? Scoring.meaning(wrongTries: wrongPicks.count) : 0 }

    // MARK: Eredmény

    private func result(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: solved && wrongPicks.isEmpty ? "checkmark.circle.fill"
                      : solved ? "exclamationmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(verdictColor)
                Text(verdictText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(verdictColor)
                Spacer()
                PointsBadge(points: points, max: Scoring.meaningMax)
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
        .padding(.top, 4)
    }

    private var verdictColor: Color {
        if solved && wrongPicks.isEmpty { return .green }
        return solved ? .orange : .red
    }

    private var verdictText: String {
        if solved && wrongPicks.isEmpty { return "Eltaláltad" }
        return solved ? "Másodikra sikerült" : "Ez volt a jó válasz"
    }

    private var suggestedRating: Rating {
        guard solved else { return .again }
        if !wrongPicks.isEmpty { return .hard }
        return elapsedMs < 6_000 ? .easy : .good
    }
}

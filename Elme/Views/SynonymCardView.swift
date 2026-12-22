import SwiftUI

/// Szinonimagyűjtés: 60 másodperc alatt minél több rokon értelmű szó.
/// Nemcsak számol: azt is nézi, hogy a szó a gyakorolt jelentéshez illik-e
/// (a szinonimaszótár megfelelő jelentése alapján, API-kulccsal pedig AI-val ellenőrizve).
struct SynonymCardView: View {
    let card: Card
    let onRated: (CardOutcome) -> Void

    private static let duration = 60
    /// Legfeljebb ennyi szinonimát várunk el egy szónál.
    private static let expectedCap = 8

    private enum Phase { case running, checking, done }

    enum Verdict: Equatable {
        /// Az elvárt lista egyik eleme (a kulcs a lista elemét jelöli).
        case expected(String)
        /// Nincs az elvárt listán, de ebben a jelentésben helyes: bónusz.
        case extra
        /// Rokon értelmű, de a szó egy másik jelentésében: nem jár érte pont.
        case otherSense
        /// A szótár nem ismeri; AI nélkül nem számoljuk.
        case unknown
        /// Az AI szerint ebben a jelentésben nem illik.
        case rejected
    }

    struct Entry: Identifiable {
        let id = UUID()
        let text: String
        var verdict: Verdict
        var note: String?
    }

    @State private var phase: Phase = .running
    @State private var remaining = SynonymCardView.duration
    @State private var input = ""
    @State private var entries: [Entry] = []
    @State private var aiChecked = false
    @State private var startedAt = Date()
    @State private var elapsedMs = 0
    @FocusState private var focused: Bool

    var body: some View {
        if let item = card.item {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Gyűjts rokon értelmű szavakat ebben a jelentésben")
                        Text(item.term).font(Theme.word(36))
                        if !item.definition.isEmpty {
                            Text(item.definition)
                                .font(Theme.body(16))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 24)

                    switch phase {
                    case .running:
                        running(item)
                    case .checking:
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Ellenőrzöm, melyik illik a jelentéshez…").foregroundStyle(.secondary)
                        }
                    case .done:
                        result(item)
                    }
                }
                .padding(Theme.padding)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                startedAt = Date()
                focused = true
            }
            .task(id: phase) {
                guard phase == .running else { return }
                while remaining > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled { return }
                    remaining -= 1
                }
                // Külön Task, hogy a fázisváltás ne szakítsa meg az AI-ellenőrzést.
                Task { await finish(item) }
            }
        } else {
            MissingItemView()
        }
    }

    // MARK: Gyűjtés

    private func running(_ item: Item) -> some View {
        let context = SenseContext(item: item, cap: Self.expectedCap)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(remaining)")
                    .font(.system(size: 34, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(remaining <= 10 ? Color.red : Color.primary)
                Text("mp").foregroundStyle(.secondary)
                Spacer()
                Text("\(hitCount) / \(context.expected.count)")
                    .font(Theme.word(26))
                    .contentTransition(.numericText())
            }

            TextField("Rokon értelmű szó…", text: $input)
                .font(Theme.body(22))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.next)
                .onSubmit { add(item) }
            Divider()

            FlowList(entries.map { chip($0) })

            PrimaryButton(title: "Kész") {
                Task { await finish(item) }
            }
            .padding(.top, 8)
        }
    }

    private func chip(_ entry: Entry) -> AnyView {
        let style = Self.style(for: entry.verdict)
        return AnyView(
            Label(entry.text, systemImage: style.icon)
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(style.color.opacity(0.12)))
                .foregroundStyle(style.color)
        )
    }

    private static func style(for verdict: Verdict) -> (icon: String, color: Color) {
        switch verdict {
        case .expected: return ("checkmark", .green)
        case .extra: return ("plus", .blue)
        case .otherSense: return ("arrow.triangle.branch", .orange)
        case .unknown: return ("questionmark", .secondary)
        case .rejected: return ("xmark", .red)
        }
    }

    // MARK: Eredmény

    private func result(_ item: Item) -> some View {
        let context = SenseContext(item: item, cap: Self.expectedCap)
        let found = Set(entries.compactMap { entry -> String? in
            if case .expected(let key) = entry.verdict { return key }
            return nil
        })
        let score = Scoring.synonyms(hits: hitCount, extra: extraCount, expected: context.expected.count)
        let notCounted = entries.filter { [Verdict.otherSense, .unknown, .rejected].contains($0.verdict) }

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(hitCount) / \(context.expected.count)").font(Theme.word(44))
                Text("eltalálva").font(Theme.body(18)).foregroundStyle(.secondary)
                Spacer()
                PointsBadge(points: score.points, max: score.max)
            }
            if extraCount > 0 {
                Text("+ \(extraCount) további, ide illő szinonima (bónusz)")
                    .font(.subheadline)
                    .foregroundStyle(.blue)
            }
            Text(aiChecked
                 ? "Az AI ellenőrizte, hogy a szavaid ebben a jelentésben illenek-e."
                 : "A szinonimaszótár ehhez a jelentéshez tartozó csoportja alapján számolva.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Az elvárt lista")
                FlowList(context.expected.map { (word: String) -> AnyView in
                    let hit = found.contains(word)
                    return AnyView(
                        Label(word, systemImage: hit ? "checkmark.circle.fill" : "circle")
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill((hit ? Color.green : Color.secondary).opacity(0.12)))
                            .foregroundStyle(hit ? Color.green : Color.primary)
                    )
                })
            }

            if !notCounted.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Nem számolt szavak")
                    ForEach(notCounted) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: Self.style(for: entry.verdict).icon)
                                .foregroundStyle(Self.style(for: entry.verdict).color)
                            Text(entry.text).font(.subheadline.weight(.medium))
                            Text(reason(for: entry))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !context.otherSenses.isEmpty {
                DisclosureGroup("Más jelentésben rokon (\(context.otherSenses.count))") {
                    Text(context.otherSenses.joined(separator: ", "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
                .font(.subheadline)
            }

            RatingBar(suggested: suggestedRating(expected: context.expected.count)) { rating in
                onRated(CardOutcome(rating: rating, durationMs: elapsedMs, hintLevel: 0,
                                    answer: entries.map(\.text).joined(separator: ", "),
                                    points: score.points, maxPoints: score.max,
                                    hits: hitCount, total: context.expected.count))
            }
        }
    }

    private func reason(for entry: Entry) -> String {
        if let note = entry.note, !note.isEmpty { return note }
        switch entry.verdict {
        case .otherSense: return "a szó egy másik jelentésében rokon"
        case .unknown: return "nincs a szótárban, AI nélkül nem ellenőrizhető"
        case .rejected: return "ebben a jelentésben nem illik"
        default: return ""
        }
    }

    // MARK: Logika

    private func add(_ item: Item) {
        let text = Thesaurus.clean(input)
        input = ""
        focused = true
        guard !text.isEmpty, !entries.contains(where: { $0.text == text }),
              text != Thesaurus.clean(item.term) else { return }
        let context = SenseContext(item: item, cap: Self.expectedCap)
        let alreadyMatched = Set(entries.compactMap { entry -> String? in
            if case .expected(let key) = entry.verdict { return key }
            return nil
        })
        withAnimation {
            entries.append(Entry(text: text, verdict: context.classify(text, alreadyMatched: alreadyMatched)))
        }
    }

    private var hitCount: Int {
        entries.filter { if case .expected = $0.verdict { return true } else { return false } }.count
    }

    private var extraCount: Int { entries.filter { $0.verdict == .extra }.count }

    @MainActor
    private func finish(_ item: Item) async {
        guard phase == .running else { return }
        elapsedMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        focused = false

        if !entries.isEmpty, let client = try? AIClient.fromSettings() {
            withAnimation { phase = .checking }
            let judgements = try? await client.judgeSynonyms(term: item.term, definition: item.definition,
                                                             words: entries.map(\.text))
            if let judgements {
                apply(judgements, context: SenseContext(item: item, cap: Self.expectedCap))
                aiChecked = true
            }
        }
        withAnimation { phase = .done }
    }

    /// Az AI döntése felülírja a szótár alapú besorolást.
    private func apply(_ judgements: [SynonymJudgement], context: SenseContext) {
        var matched = Set<String>()
        for index in entries.indices {
            let word = entries[index].text
            guard let judgement = judgements.first(where: { Thesaurus.clean($0.word) == word }) else { continue }
            if judgement.fits {
                if let key = context.expectedKey(for: word, excluding: matched) {
                    entries[index].verdict = .expected(key)
                    matched.insert(key)
                } else {
                    entries[index].verdict = .extra
                }
                entries[index].note = nil
            } else {
                entries[index].verdict = .rejected
                entries[index].note = judgement.note
            }
        }
    }

    private func suggestedRating(expected: Int) -> Rating {
        guard expected > 0 else { return .good }
        return Scoring.suggestedRating(ratio: Double(hitCount) / Double(expected))
    }
}

// MARK: - A gyakorolt jelentés

/// Kiválasztja a szinonimaszótárból azt a jelentéscsoportot, amelyik a legjobban illik
/// az elem saját szinonimáihoz és meghatározásához; ebből áll az elvárt lista.
struct SenseContext {
    let expected: [String]
    /// A kiválasztott jelentés összes szava (az elvártakon túl bónuszt érnek).
    let sameSense: Set<String>
    /// Más jelentésekben rokon szavak (nem érnek pontot).
    let otherSenses: [String]

    init(item: Item, cap: Int) {
        let senses = Thesaurus.shared.senses(for: item.term).map { $0.map(Thesaurus.clean) }
        let own = item.synonyms.map(Thesaurus.clean)
        let definitionWords = Set(
            (item.definition + " " + item.example)
                .lowercased()
                .components(separatedBy: CharacterSet.letters.inverted)
                .filter { $0.count >= 4 }
        )

        // A legjobban illő jelentés: átfedés a saját szinonimákkal (erősebb) és a meghatározás szavaival.
        var bestIndex: Int?
        var bestScore = 0
        for (index, sense) in senses.enumerated() {
            let set = Set(sense)
            let score = own.filter { set.contains($0) }.count * 3
                + sense.filter { word in definitionWords.contains { $0.hasPrefix(String(word.prefix(5))) } }.count
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        // Ha nincs saját adat, és csak egy jelentés van, az az.
        if bestIndex == nil && senses.count == 1 { bestIndex = 0 }

        let target = bestIndex.map { senses[$0] } ?? []
        let term = Thesaurus.clean(item.term)

        var list: [String] = []
        var seen = Set<String>()
        for word in own + target where !word.isEmpty && word != term && seen.insert(word).inserted {
            list.append(word)
            if list.count >= cap { break }
        }
        // Ha a jelentés nem dönthető el és nincs saját lista, az első jelentésből dolgozunk.
        if list.isEmpty, let first = senses.first {
            for word in first where word != term && seen.insert(word).inserted {
                list.append(word)
                if list.count >= cap { break }
            }
        }
        expected = list

        var same = Set(own).union(target)
        if bestIndex == nil, let first = senses.first { same.formUnion(first) }
        sameSense = same

        var others: [String] = []
        var otherSeen = same
        for (index, sense) in senses.enumerated() where index != bestIndex {
            for word in sense where word != term && otherSeen.insert(word).inserted {
                others.append(word)
            }
        }
        otherSenses = others
    }

    func expectedKey(for word: String, excluding matched: Set<String>) -> String? {
        expected.first { key in
            !matched.contains(key) && TextTools.match(answer: word, expected: key) != .wrong
        }
    }

    func classify(_ word: String, alreadyMatched: Set<String>) -> SynonymCardView.Verdict {
        if let key = expectedKey(for: word, excluding: alreadyMatched) { return .expected(key) }
        if sameSense.contains(where: { TextTools.match(answer: word, expected: $0) != .wrong }) { return .extra }
        if otherSenses.contains(where: { TextTools.match(answer: word, expected: $0) != .wrong }) { return .otherSense }
        return .unknown
    }
}

/// Egyszerű, sortörő elrendezés címkékhez (iOS 16+ Layout).
struct FlowList: View {
    let views: [AnyView]
    init(_ views: [AnyView]) { self.views = views }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(views.indices, id: \.self) { views[$0] }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

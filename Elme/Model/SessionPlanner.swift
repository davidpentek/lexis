import Foundation

enum SessionMode {
    /// Teljes napi menet a beállított időkerettel.
    case full(minutes: Int)
    /// Gyors mód: kb. 2 perc, csak esedékes ismétlések.
    case quick
}

enum MemoryMode: String, CaseIterable, Identifiable {
    case words, images
    var id: String { rawValue }

    var label: String {
        switch self {
        case .words: return "Szópárok"
        case .images: return "Képek"
        }
    }

    /// Hány pár van egy körben.
    var pairs: Int { self == .words ? 6 : 8 }
}

/// Hány blokk fér bele egy adott időkeretbe. A kártyás rész aránya fix: 65% ismétlés, 35% új szó.
struct SessionPlan: Equatable {
    static let newShare = 0.35

    var warmupRounds: Int
    var memoryRounds: Int
    /// Ennyi kártyás feladat fér a menetbe (ismétlés + új).
    var slots: Int
    var reviewCap: Int
    var newCap: Int

    init(warmupRounds: Int, memoryRounds: Int, slots: Int, includeNew: Bool = true) {
        self.warmupRounds = warmupRounds
        self.memoryRounds = memoryRounds
        self.slots = slots
        let new = includeNew ? Int((Double(slots) * Self.newShare).rounded()) : 0
        self.newCap = new
        self.reviewCap = slots - new
    }

    static func forMinutes(_ minutes: Int) -> SessionPlan {
        switch minutes {
        case ..<8: return SessionPlan(warmupRounds: 1, memoryRounds: 1, slots: 11)
        case 8..<13: return SessionPlan(warmupRounds: 1, memoryRounds: 1, slots: 20)
        default: return SessionPlan(warmupRounds: 2, memoryRounds: 2, slots: 31)
        }
    }

    static let quick = SessionPlan(warmupRounds: 0, memoryRounds: 0, slots: 8, includeNew: false)

    static func forMode(_ mode: SessionMode) -> SessionPlan {
        switch mode {
        case .full(let minutes): return forMinutes(minutes)
        case .quick: return quick
        }
    }
}

struct TrainingStep: Identifiable {
    enum Kind {
        case fluency(WarmupTask)
        case memory(MemoryMode)
        case card(Card, CardTask)
        case summary
    }

    let id = UUID()
    let kind: Kind
}

enum SessionPlanner {

    /// Esedékes ismétlés: már látott elem, aminek lejárt az ideje.
    static func isDueReview(_ card: Card, now: Date) -> Bool {
        card.isActive && card.reps > 0 && card.due <= now
    }

    /// Teljesen új elem: még egyszer sem gyakoroltad.
    static func isNew(_ card: Card) -> Bool {
        card.isActive && card.reps == 0
    }

    /// Hiányzó szó: csak egyszavas szónál, és csak ha van mondat a szóval, vagy az AI tud írni egyet.
    static func canCloze(_ item: Item, aiAvailable: Bool) -> Bool {
        guard item.kind == .word, !item.term.contains(" ") else { return false }
        return aiAvailable || Cloze.storedSentence(for: item) != nil
    }

    /// Mit jelent?: kell legalább 3 másik, meghatározással rendelkező elem a rossz válaszokhoz.
    static let meaningDistractors = 3

    /// Melyik feladat jöjjön ennél az ismétlésnél. Új elemnél és visszaesés után mindig a meghatározás;
    /// egyébként a lehetséges feladatok sorban váltakoznak
    /// (meghatározás → szinonimák → hiányzó szó → mit jelent? → …).
    /// `definedCount`: hány elemnek van meghatározása (a "Mit jelent?" rossz válaszaihoz).
    static func task(for card: Card, aiAvailable: Bool, definedCount: Int) -> CardTask {
        guard let item = card.item, card.reps > 0, card.state != .relearning else { return .recall }
        var options: [CardTask] = [.recall]
        let canMeaning = !item.definition.isEmpty && definedCount > meaningDistractors
        switch item.kind {
        case .word:
            if item.hasSynonyms { options.append(.synonyms) }
            if canCloze(item, aiAvailable: aiAvailable) { options.append(.cloze) }
            if canMeaning { options.append(.meaning) }
        case .expression, .concept:
            if canMeaning { options.append(.meaning) }
        case .person:
            break
        }
        return options[card.reps % options.count]
    }

    /// Mennyire "felejtődik" már egy kártya (minél kisebb, annál sürgősebb).
    static func retrievability(_ card: Card, now: Date) -> Double {
        guard let last = card.lastReview else { return 0 }
        let elapsed = now.timeIntervalSince(last) / 86_400
        return FSRS().retrievability(elapsedDays: max(elapsed, 0), stability: card.stability)
    }

    /// Melyik memóriajáték jön ma (naponta váltakozik).
    static func memoryModeForToday(offset: Int = 0) -> MemoryMode {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return (day + offset) % 2 == 0 ? .words : .images
    }

    static func build(mode: SessionMode, cards: [Card], warmupHistory: [FluencyRun], now: Date = Date()) -> [TrainingStep] {
        let plan = SessionPlan.forMode(mode)
        let aiAvailable = AIClient.isConfigured
        let definedCount = cards.filter(\.isActive).compactMap(\.item).filter { !$0.definition.isEmpty }.count
        var steps: [TrainingStep] = []

        // 1. Bemelegítés: mindig új, még nem kapott feladat
        for task in WarmupGenerator.next(count: plan.warmupRounds, history: warmupHistory) {
            steps.append(TrainingStep(kind: .fluency(task)))
        }

        // 2. Memóriajáték
        for offset in 0..<plan.memoryRounds {
            steps.append(TrainingStep(kind: .memory(memoryModeForToday(offset: offset))))
        }

        // 3. Ismétlés (65%): a legsürgősebbek (legkisebb felidézési esély) – a többi kivár.
        let due = cards.filter { isDueReview($0, now: now) }
            .sorted { retrievability($0, now: now) < retrievability($1, now: now) }
        let reviews = Array(due.prefix(plan.reviewCap))

        // 4. Új szavak (35%): az arány fix, a lemaradás nem szorítja ki őket.
        //    Előbb a saját felírt kifejezések, aztán a szavak és fogalmak felvételi sorrendben.
        let newCards = cards.filter(isNew).sorted { a, b in
            let aExpr = a.item?.kind == .expression, bExpr = b.item?.kind == .expression
            if aExpr != bExpr { return aExpr }
            return (a.item?.createdAt ?? now) < (b.item?.createdAt ?? now)
        }
        let news = Array(newCards.prefix(plan.newCap))

        // Az új szavakat elosztjuk az ismétlések között, hogy ne a végére torlódjanak.
        var mixed: [Card] = []
        var reviewQueue = reviews.shuffled()[...]
        var newQueue = news[...]
        while !reviewQueue.isEmpty || !newQueue.isEmpty {
            // Kb. 2 ismétlés : 1 új (65/35)
            for _ in 0..<2 { if let card = reviewQueue.popFirst() { mixed.append(card) } }
            if let card = newQueue.popFirst() { mixed.append(card) }
        }
        for card in mixed {
            steps.append(TrainingStep(kind: .card(card, task(for: card, aiAvailable: aiAvailable, definedCount: definedCount))))
        }

        // 5. Lezárás
        steps.append(TrainingStep(kind: .summary))
        return steps
    }

    /// A "Ma" képernyő számlálói.
    static func counts(cards: [Card], now: Date = Date()) -> (due: Int, new: Int) {
        (cards.filter { isDueReview($0, now: now) }.count,
         cards.filter(isNew).count)
    }
}

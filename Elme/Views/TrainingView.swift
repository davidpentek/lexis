import SwiftUI
import SwiftData

/// A napi menet: bemelegítés → memóriajáték → ismétlés és új szavak vegyesen → lezárás.
struct TrainingView: View {
    let mode: SessionMode

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allCards: [Card]
    @Query private var warmupRuns: [FluencyRun]

    @State private var steps: [TrainingStep] = []
    @State private var index = 0
    @State private var started = false
    @State private var requeued: Set<UUID> = []
    @State private var results: [TaskResult] = []
    @State private var runningPoints = 0

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if index < steps.count {
                stepView(steps[index])
                    .id(steps[index].id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .opacity))
            } else {
                Spacer()
                ProgressView()
                Spacer()
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            steps = SessionPlanner.build(mode: mode, cards: allCards, warmupHistory: warmupRuns)
        }
    }

    // MARK: Felső sáv

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                }
                .foregroundStyle(.secondary)
                Spacer()
                Text(phaseLabel)
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(runningPoints) p")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 36, alignment: .trailing)
                    .contentTransition(.numericText())
            }
            ProgressView(value: Double(index), total: Double(max(steps.count - 1, 1)))
                .tint(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var phaseLabel: String {
        guard index < steps.count else { return "" }
        switch steps[index].kind {
        case .fluency: return "BEMELEGÍTÉS"
        case .memory: return "MEMÓRIAJÁTÉK"
        case .summary: return "LEZÁRÁS"
        case .card(let card, let task):
            if card.reps == 0 { return "ÚJ SZÓ" }
            switch task {
            case .recall: return "ISMÉTLÉS"
            case .synonyms: return "ISMÉTLÉS · SZINONIMÁK"
            case .cloze: return "ISMÉTLÉS · HIÁNYZÓ SZÓ"
            case .meaning: return "ISMÉTLÉS · MIT JELENT?"
            }
        }
    }

    // MARK: Lépések

    @ViewBuilder
    private func stepView(_ step: TrainingStep) -> some View {
        switch step.kind {
        case .fluency(let task) where task.kind == .oddOneOut:
            OddOneOutView(task: task) { correct in
                // A FluencyRun.count a bemelegítés pontja a statisztikában.
                let run = FluencyRun(prompt: task.prompt, words: correct, kind: task.kind.rawValue)
                run.count = correct.count * Scoring.oddOneOutHit
                context.insert(run)
                try? context.save()
                if !correct.isEmpty {
                    record(TaskResult(task: .fluency, points: run.count, maxPoints: 0,
                                      hits: correct.count, total: 0))
                }
                advance()
            }
        case .fluency(let task):
            FluencySprintView(task: task) { words in
                // Kihagyott feladatot is elmentünk, hogy soha ne jöjjön újra.
                context.insert(FluencyRun(prompt: task.prompt, words: words, kind: task.kind.rawValue))
                try? context.save()
                if !words.isEmpty {
                    record(TaskResult(task: .fluency, points: words.count, maxPoints: 0,
                                      hits: words.count, total: 0))
                }
                advance()
            }
        case .memory(let memoryMode):
            MemoryGameView(mode: memoryMode) { result in
                if let result {
                    record(TaskResult(task: .memory, points: result.points,
                                      maxPoints: Scoring.memoryMax(pairs: result.pairs),
                                      hits: result.pairs, total: result.moves))
                }
                advance()
            }
        case .card(let card, _) where !card.isActive:
            MissingItemView(onSkip: advance)
        case .card(let card, let task):
            switch task {
            case .recall:
                RecallCardView(card: card) { rate(card, task, $0) }
            case .synonyms:
                SynonymCardView(card: card) { rate(card, task, $0) }
            case .cloze:
                ClozeCardView(card: card, onRated: { rate(card, task, $0) },
                              onUnavailable: { replaceUnavailable(card) })
            case .meaning:
                MeaningCardView(card: card, onRated: { rate(card, task, $0) },
                                onUnavailable: { replaceUnavailable(card) })
            }
        case .summary:
            SummaryView(results: results, tomorrow: tomorrowCount) {
                dismiss()
            }
        }
    }

    private func rate(_ card: Card, _ task: CardTask, _ outcome: CardOutcome) {
        FSRS().review(card, rating: outcome.rating)

        let log = ReviewLog(rating: outcome.rating.rawValue, durationMs: outcome.durationMs,
                            hintLevel: outcome.hintLevel, answer: outcome.answer, module: card.module)
        log.taskRaw = task.taskType.rawValue
        log.points = outcome.points
        log.maxPoints = outcome.maxPoints
        log.hits = outcome.hits
        log.total = outcome.total
        context.insert(log)
        log.card = card
        try? context.save()

        record(TaskResult(task: task.taskType, points: outcome.points, maxPoints: outcome.maxPoints,
                          hits: outcome.hits, total: outcome.total))

        // "Nem ment" → a szó egyszer még visszajön a menet végén, meghatározással.
        if outcome.rating == .again && !requeued.contains(card.id) && !steps.isEmpty {
            requeued.insert(card.id)
            steps.insert(TrainingStep(kind: .card(card, .recall)), at: steps.count - 1)
        }
        advance()
    }

    /// Ha a Hiányzó szó / Mit jelent? feladat nem állítható össze (nincs mondat vagy kevés a meghatározás), ugyanez a szó meghatározással jön helyette,
    /// így nem marad ki és nem veszik el a pont.
    private func replaceUnavailable(_ card: Card) {
        if index + 1 <= steps.count {
            steps.insert(TrainingStep(kind: .card(card, .recall)), at: index + 1)
        }
        advance()
    }

    private func record(_ result: TaskResult) {
        results.append(result)
        withAnimation { runningPoints += result.points }
    }

    private func advance() {
        withAnimation(.easeInOut(duration: 0.25)) {
            index += 1
        }
    }

    private var tomorrowCount: Int {
        let cal = Calendar.current
        let endOfTomorrow = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: Date())) ?? Date()
        return allCards.filter { $0.isActive && $0.reps > 0 && $0.due < endOfTomorrow && $0.due > Date() }.count
    }
}

// MARK: - Lezárás

struct SummaryView: View {
    let results: [TaskResult]
    let tomorrow: Int
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if results.isEmpty {
                    Text("Mára nincs több teendő.")
                        .font(Theme.word(34))
                        .padding(.top, 60)
                    Text("Írj fel új kifejezéseket, keress szavakat a Szótárban, vagy nézz vissza holnap.")
                        .font(Theme.body(17))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Mai eredmény").padding(.top, 32)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(totalPoints)").font(Theme.word(64))
                            Text("pont").font(Theme.body(22)).foregroundStyle(.secondary)
                        }
                    }

                    VStack(spacing: 0) {
                        ForEach(TaskType.allCases) { task in
                            if let line = line(for: task) {
                                row(task.label, line.detail, line.points)
                                Divider()
                            }
                        }
                    }

                    Text(tomorrow == 0 ? "Holnapra nincs ütemezett ismétlés." : "Holnap \(tomorrow) ismétlés vár.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                PrimaryButton(title: "Bezárás", action: onDone)
                    .padding(.top, 8)
            }
            .padding(Theme.padding)
        }
    }

    private var totalPoints: Int { results.reduce(0) { $0 + $1.points } }

    private func line(for task: TaskType) -> (detail: String, points: Int)? {
        let items = results.filter { $0.task == task }
        guard !items.isEmpty else { return nil }
        let points = items.reduce(0) { $0 + $1.points }
        switch task {
        case .recall:
            let ok = items.filter { $0.points > 0 }.count
            return ("\(ok) / \(items.count) eltalálva", points)
        case .synonyms:
            let hits = items.reduce(0) { $0 + $1.hits }
            let total = items.reduce(0) { $0 + $1.total }
            return ("\(hits) / \(total) szinonima", points)
        case .cloze:
            let ok = items.filter { $0.points > 0 }.count
            return ("\(ok) / \(items.count) mondat kiegészítve", points)
        case .meaning:
            let ok = items.filter { $0.hits > 0 }.count
            return ("\(ok) / \(items.count) jelentés eltalálva", points)
        case .rephrase:
            return ("\(items.count) mondat", points)
        case .fluency:
            let hits = items.reduce(0) { $0 + $1.hits }
            return ("\(hits) jó válasz", points)
        case .memory:
            let pairs = items.reduce(0) { $0 + $1.hits }
            let moves = items.reduce(0) { $0 + $1.total }
            return ("\(pairs) pár, \(moves) lépés", points)
        }
    }

    private func row(_ title: String, _ detail: String, _ points: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(points) p").font(Theme.word(22))
        }
        .padding(.vertical, 12)
    }
}

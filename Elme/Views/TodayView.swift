import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query private var cards: [Card]
    @Query(sort: \Item.createdAt) private var items: [Item]
    @Query private var logs: [ReviewLog]
    @Query private var fluencyRuns: [FluencyRun]
    @Query private var gameRuns: [GameRun]
    @AppStorage(SettingsKey.dailyMinutes) private var dailyMinutes = DailyBudget.defaultMinutes

    @State private var cover: Cover?
    @State private var showSettings = false
    @State private var supplying = false

    private enum Cover: Identifiable {
        case full, quick, memory(MemoryMode)
        var id: String {
            switch self {
            case .full: return "full"
            case .quick: return "quick"
            case .memory(let mode): return "memory-\(mode.rawValue)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    todayScore
                    if let word = wordOfTheDay {
                        wordCard(word)
                    }
                    stats
                    actions
                    memorySection
                }
                .padding(Theme.padding)
            }
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(item: $cover) { cover in
                switch cover {
                case .full: TrainingView(mode: .full(minutes: dailyMinutes))
                case .quick: TrainingView(mode: .quick)
                case .memory(let mode): StandaloneMemoryGame(mode: mode)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .task {
                // Ha fogy a gyakorolatlan szó, a háttérben kér újakat az AI-tól.
                supplying = true
                await WordSupply.topUpIfNeeded(in: context, dailyNew: SessionPlan.forMinutes(dailyMinutes).newCap)
                supplying = false
            }
        }
    }

    // MARK: Részek

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date().huLong)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Ma")
                    .font(Theme.word(40))
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.top, 12)
    }

    /// A mai pontszám és a szinonima-arány, ha már gyakoroltál ma.
    @ViewBuilder
    private var todayScore: some View {
        let today = DailyStats.compute(logs: logs, fluency: fluencyRuns, games: gameRuns, days: 1).last
        if let today, today.points > 0 {
            HStack(spacing: 0) {
                stat(value: "\(today.points)", label: "pont ma", detail: nil)
                Divider().frame(height: 44)
                stat(value: today.synonymTotal > 0 ? "\(today.synonymHits)/\(today.synonymTotal)" : "–",
                     label: "szinonima", detail: nil)
                Divider().frame(height: 44)
                stat(value: today.recallTotal > 0 ? "\(today.recallHits)/\(today.recallTotal)" : "–",
                     label: "előhívás", detail: nil)
            }
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private func wordCard(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("A nap szava")
            Text(item.term)
                .font(Theme.word(34))
            Text(item.definition)
                .font(Theme.body(18))
                .foregroundStyle(Color.primary.opacity(0.85))
            let synonyms = item.synonyms.isEmpty ? Thesaurus.shared.allSynonyms(for: item.term) : item.synonyms
            if !synonyms.isEmpty {
                Text("≈ " + synonyms.prefix(3).joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !item.example.isEmpty {
                Text("„\(item.example)”")
                    .font(Theme.body(16).italic())
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
    }

    private var stats: some View {
        let c = SessionPlanner.counts(cards: cards)
        let plan = SessionPlan.forMinutes(dailyMinutes)
        return HStack(spacing: 0) {
            stat(value: "\(min(c.due, plan.reviewCap))", label: "ismétlés", detail: c.due > plan.reviewCap ? "\(c.due) esedékes" : nil)
            Divider().frame(height: 44)
            stat(value: "\(min(c.new, plan.newCap))", label: "új szó", detail: newDetail(stock: c.new, needed: plan.newCap))
            Divider().frame(height: 44)
            stat(value: "~\(dailyMinutes)", label: "perc", detail: nil)
        }
    }

    private func newDetail(stock: Int, needed: Int) -> String? {
        if supplying && stock < needed * WordSupply.reserveDays { return "új szavak jönnek…" }
        if stock < needed { return "kevés készleten" }
        return nil
    }

    private func stat(value: String, label: String, detail: String?) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.word(26))
            Text(label).font(.footnote).foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.caption2).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            PrimaryButton(title: "Tréning indítása", systemImage: "play.fill") {
                cover = .full
            }
            SecondaryButton(title: "Gyors mód (~2 perc, csak ismétlés)", systemImage: "bolt") {
                cover = .quick
            }
            .disabled(SessionPlanner.counts(cards: cards).due == 0)
        }
    }

    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Memóriajáték")
            HStack(spacing: 12) {
                ForEach(MemoryMode.allCases) { mode in
                    Button {
                        cover = .memory(mode)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: mode == .words ? "textformat" : "square.grid.2x2")
                                .font(.title2)
                            Text(mode.label).font(.headline)
                            Text(mode == .words ? "szó ≈ szinonima párok" : "egyforma képpárok")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let best = best(mode) {
                                Text("Legjobb: \(best) p").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func best(_ mode: MemoryMode) -> Int? {
        gameRuns.filter { $0.mode == mode }.map(\.points).max()
    }

    // MARK: A nap szava

    /// Naponta változó, determinisztikus választás a szavak közül.
    private var wordOfTheDay: Item? {
        let words = items.filter { $0.kind == .word && $0.isComplete }
        guard !words.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return words[day % words.count]
    }
}

import SwiftUI
import SwiftData
import Charts

/// Haladás: napi pontok, szinonima-arány, modulok és játékok.
struct StatsView: View {
    @Query private var cards: [Card]
    @Query(sort: \ReviewLog.date, order: .reverse) private var logs: [ReviewLog]
    @Query(sort: \FluencyRun.date, order: .reverse) private var runs: [FluencyRun]
    @Query(sort: \GameRun.date, order: .reverse) private var games: [GameRun]

    @State private var selectedDay: Date?

    private var days: [DayStats] {
        DailyStats.compute(logs: logs, fluency: runs, games: games, days: 14)
    }

    var body: some View {
        NavigationStack {
            List {
                let days = self.days
                let today = days.last ?? DayStats(day: Date())

                Section {
                    HStack(spacing: 0) {
                        big("\(today.points)", "pont ma")
                        big("\(weekAverage(days))", "napi átlag (7 nap)")
                        big("\(days.filter { $0.points > 0 }.count)", "aktív nap (14)")
                    }
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                }

                Section {
                    pointsChart(days)
                        .frame(height: 180)
                        .padding(.vertical, 8)
                } header: {
                    Text("Napi pontszám")
                } footer: {
                    Text("Előhívás 10, szinonima 5 (bónusz 3), Mondd másképp 15, memóriajáték páronként 10, bemelegítés szavanként 1 pont. Koppints egy napra a részletekért.")
                }

                if let day = selected(days) {
                    Section(day.day.huLong) {
                        detailRow("Pont", "\(day.points)")
                        detailRow("Előhívás", day.recallTotal > 0 ? "\(day.recallHits) / \(day.recallTotal)" : "–")
                        detailRow("Szinonimák", day.synonymTotal > 0 ? "\(day.synonymHits) / \(day.synonymTotal)" : "–")
                        detailRow("Bemelegítés", day.fluencyWords > 0 ? "\(day.fluencyWords) pont" : "–")
                        detailRow("Memóriajáték", day.memoryPoints > 0 ? "\(day.memoryPoints) pont" : "–")
                    }
                }

                Section {
                    if days.contains(where: { $0.synonymRate != nil }) {
                        synonymChart(days)
                            .frame(height: 160)
                            .padding(.vertical, 8)
                    } else {
                        Text("Még nincs szinonimagyűjtés. A szavak szinonima-kártyái a felvételük után 2 nappal jönnek először.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Szinonimák: eltalált arány")
                }

                Section {
                    ForEach(Module.active) { module in
                        moduleRow(module)
                    }
                } header: {
                    Text("Modulok")
                } footer: {
                    Text("Stabil: a becslés szerint legalább 3 hétig megmarad.")
                }

                Section("Memóriajáték") {
                    if games.isEmpty {
                        Text("Még nincs játék.").foregroundStyle(.secondary)
                    } else {
                        ForEach(games.prefix(6)) { game in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(game.mode.label)
                                    Text("\(game.date.huShort) · \(game.moves) lépés · \(game.seconds) mp")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(game.points) p").font(Theme.word(20))
                            }
                        }
                    }
                }

                Section("Bemelegítés") {
                    if runs.isEmpty {
                        Text("Még nincs sprint.").foregroundStyle(.secondary)
                    } else {
                        ForEach(runs.prefix(6)) { run in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(run.prompt)
                                    Text(run.date.huShort).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(run.count)").font(Theme.word(20))
                            }
                        }
                    }
                }
            }
            .navigationTitle("Haladás")
        }
    }

    // MARK: Grafikonok

    private func pointsChart(_ days: [DayStats]) -> some View {
        Chart(days) { day in
            BarMark(
                x: .value("Nap", day.day, unit: .day),
                y: .value("Pont", day.points),
                width: .ratio(0.6)
            )
            .foregroundStyle(isSelected(day) ? Color.accentColor : Color.accentColor.opacity(0.55))
            .cornerRadius(4)
            .annotation(position: .top, spacing: 2) {
                if isSelected(day) || (selectedDay == nil && day.id == days.last?.id && day.points > 0) {
                    Text("\(day.points)").font(.caption2.weight(.semibold)).foregroundStyle(.primary)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.defaultDigits), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel()
            }
        }
        .chartXSelection(value: $selectedDay)
    }

    private func synonymChart(_ days: [DayStats]) -> some View {
        Chart(days.filter { $0.synonymRate != nil }) { day in
            BarMark(
                x: .value("Nap", day.day, unit: .day),
                y: .value("Arány", (day.synonymRate ?? 0) * 100),
                width: .ratio(0.6)
            )
            .foregroundStyle(Color.accentColor.opacity(0.75))
            .cornerRadius(4)
            .annotation(position: .top, spacing: 2) {
                Text("\(day.synonymHits)/\(day.synonymTotal)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: (days.first?.day ?? Date())...(days.last?.day ?? Date()).addingTimeInterval(86_400))
        .chartYScale(domain: 0...110)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 50.0, 100.0]) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text("\(Int(v))%") }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.defaultDigits), centered: true)
            }
        }
    }

    private func isSelected(_ day: DayStats) -> Bool {
        guard let selectedDay else { return false }
        return Calendar.current.isDate(day.day, inSameDayAs: selectedDay)
    }

    private func selected(_ days: [DayStats]) -> DayStats? {
        guard let selectedDay else { return nil }
        return days.first { Calendar.current.isDate($0.day, inSameDayAs: selectedDay) }
    }

    private func weekAverage(_ days: [DayStats]) -> Int {
        let week = days.suffix(7)
        guard !week.isEmpty else { return 0 }
        return week.reduce(0) { $0 + $1.points } / week.count
    }

    // MARK: Sorok

    private func moduleRow(_ module: Module) -> some View {
        let moduleCards = cards.filter { $0.isActive && $0.module == module }
        let stable = moduleCards.filter(\.isStable).count
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        let moduleLogs = logs.filter { $0.module == module && $0.date >= cutoff && $0.task == .recall }
        let ok = moduleLogs.filter { $0.rating > 1 }.count
        let rate = moduleLogs.isEmpty ? nil : Int((Double(ok) / Double(moduleLogs.count) * 100).rounded())

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(module.label).font(.headline)
                Spacer()
                Text(rate.map { "\($0)% előhívás (30 nap)" } ?? "még nincs adat")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(stable), total: Double(max(moduleCards.count, 1)))
                .tint(.primary)
            Text("\(stable) / \(moduleCards.count) kártya stabil")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func big(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.word(28))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

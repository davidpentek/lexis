import Foundation

/// Egy nap összesített eredménye a Haladás és a Ma képernyőhöz.
struct DayStats: Identifiable {
    let day: Date
    var points = 0
    var synonymHits = 0
    var synonymTotal = 0
    var recallHits = 0
    var recallTotal = 0
    var fluencyWords = 0
    var memoryPoints = 0
    var cards = 0

    var id: Date { day }

    var synonymRate: Double? {
        synonymTotal > 0 ? Double(synonymHits) / Double(synonymTotal) : nil
    }
}

enum DailyStats {
    /// Az utolsó `days` nap, a legrégebbitől a mai napig (üres napokkal együtt).
    static func compute(logs: [ReviewLog], fluency: [FluencyRun], games: [GameRun], days: Int) -> [DayStats] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let first = cal.date(byAdding: .day, value: -(days - 1), to: today) else { return [] }

        var byDay: [Date: DayStats] = [:]
        for offset in 0..<days {
            if let day = cal.date(byAdding: .day, value: offset, to: first) {
                byDay[day] = DayStats(day: day)
            }
        }

        for log in logs where log.date >= first {
            let day = cal.startOfDay(for: log.date)
            guard var stats = byDay[day] else { continue }
            stats.points += log.points
            stats.cards += 1
            switch log.task {
            case .synonyms:
                stats.synonymHits += log.hits
                stats.synonymTotal += log.total
            case .recall:
                stats.recallTotal += 1
                if log.rating > 1 { stats.recallHits += 1 }
            default:
                break
            }
            byDay[day] = stats
        }
        for run in fluency where run.date >= first {
            let day = cal.startOfDay(for: run.date)
            guard var stats = byDay[day] else { continue }
            stats.points += run.count
            stats.fluencyWords += run.count
            byDay[day] = stats
        }
        for game in games where game.date >= first {
            let day = cal.startOfDay(for: game.date)
            guard var stats = byDay[day] else { continue }
            stats.points += game.points
            stats.memoryPoints += game.points
            byDay[day] = stats
        }
        return byDay.values.sorted { $0.day < $1.day }
    }
}

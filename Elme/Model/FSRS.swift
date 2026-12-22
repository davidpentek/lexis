import Foundation

enum Rating: Int, CaseIterable, Identifiable {
    case again = 1, hard = 2, good = 3, easy = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .again: return "Nem ment"
        case .hard: return "Nehéz"
        case .good: return "Jó"
        case .easy: return "Könnyű"
        }
    }
}

/// FSRS-5 ütemező (Free Spaced Repetition Scheduler) az alapértelmezett paraméterekkel.
/// Forrás: open-spaced-repetition / fsrs4anki wiki, "The Algorithm".
struct FSRS {
    static let w: [Double] = [
        0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046,
        1.54575, 0.1192, 1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315,
        2.9898, 0.51655, 0.6621
    ]
    static let decay = -0.5
    static let factor = 19.0 / 81.0

    /// 85%: a jól menő szavak ritkábban jönnek vissza (v0.5-től; korábban 90%).
    var desiredRetention: Double = 0.85
    var maximumInterval: Double = 36_500

    // MARK: Képletek

    func retrievability(elapsedDays t: Double, stability s: Double) -> Double {
        pow(1 + Self.factor * t / max(s, 0.01), Self.decay)
    }

    func intervalDays(stability s: Double) -> Double {
        let raw = s / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
        return min(max(raw.rounded(), 1), maximumInterval)
    }

    func initialStability(_ r: Rating) -> Double {
        max(Self.w[r.rawValue - 1], 0.1)
    }

    func initialDifficulty(_ r: Rating) -> Double {
        clampDifficulty(Self.w[4] - exp(Self.w[5] * Double(r.rawValue - 1)) + 1)
    }

    func nextDifficulty(_ d: Double, _ r: Rating) -> Double {
        let delta = -Self.w[6] * Double(r.rawValue - 3)
        let damped = d + delta * (10 - d) / 9
        let reverted = Self.w[7] * initialDifficulty(.easy) + (1 - Self.w[7]) * damped
        return clampDifficulty(reverted)
    }

    func recallStability(d: Double, s: Double, r: Double, rating: Rating) -> Double {
        let hardPenalty = rating == .hard ? Self.w[15] : 1
        let easyBonus = rating == .easy ? Self.w[16] : 1
        let growth = exp(Self.w[8]) * (11 - d) * pow(s, -Self.w[9]) * (exp(Self.w[10] * (1 - r)) - 1)
        return s * (growth * hardPenalty * easyBonus + 1)
    }

    func forgetStability(d: Double, s: Double, r: Double) -> Double {
        let value = Self.w[11] * pow(d, -Self.w[12]) * (pow(s + 1, Self.w[13]) - 1) * exp(Self.w[14] * (1 - r))
        return min(value, s)
    }

    func shortTermStability(s: Double, rating: Rating) -> Double {
        s * exp(Self.w[17] * (Double(rating.rawValue) - 3 + Self.w[18]))
    }

    private func clampDifficulty(_ d: Double) -> Double { min(max(d, 1), 10) }

    // MARK: Kártya frissítése

    /// Frissíti a kártya ütemezési állapotát egy értékelés után.
    func review(_ card: Card, rating: Rating, now: Date = Date()) {
        let elapsed = card.lastReview.map { now.timeIntervalSince($0) / 86_400 } ?? 0
        let previousState = card.state

        if previousState == .new {
            card.stability = initialStability(rating)
            card.difficulty = initialDifficulty(rating)
        } else if elapsed < 1 {
            // Ugyanazon a napon ismételt kártya
            card.stability = shortTermStability(s: card.stability, rating: rating)
            card.difficulty = nextDifficulty(card.difficulty, rating)
        } else {
            let r = retrievability(elapsedDays: elapsed, stability: card.stability)
            if rating == .again {
                card.stability = forgetStability(d: card.difficulty, s: card.stability, r: r)
            } else {
                card.stability = recallStability(d: card.difficulty, s: card.stability, r: r, rating: rating)
            }
            card.difficulty = nextDifficulty(card.difficulty, rating)
        }

        card.stability = max(card.stability, 0.1)
        card.reps += 1
        card.lastReview = now

        if rating == .again {
            if previousState == .review { card.lapses += 1 }
            card.state = previousState == .review || previousState == .relearning ? .relearning : .learning
            card.due = now.addingTimeInterval(10 * 60)
        } else {
            card.state = .review
            card.due = now.addingTimeInterval(intervalDays(stability: card.stability) * 86_400)
        }
    }
}

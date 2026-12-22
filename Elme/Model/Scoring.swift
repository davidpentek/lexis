import Foundation

/// Egy feladat eredménye, amit a feladatnézetek visszaadnak.
struct CardOutcome {
    let rating: Rating
    let durationMs: Int
    let hintLevel: Int
    let answer: String
    var points: Int = 0
    var maxPoints: Int = 0
    var hits: Int = 0
    var total: Int = 0
}

/// Egy lépés eredménye a menet összesítőjéhez.
struct TaskResult {
    let task: TaskType
    let points: Int
    let maxPoints: Int
    /// Előhívásnál: sikeres-e; szinonimáknál: eltalált / elvárt; bemelegítésnél: szavak száma.
    let hits: Int
    let total: Int
}

/// Pontozási szabályok egy helyen.
enum Scoring {
    // Előhívás: pontos találat 10, kis eltérés vagy rokon értelmű szó 6, segítségenként −2 (legalább 2).
    static let recallMax = 10

    static func recall(match: AnswerMatch, hints: Int) -> Int {
        let base: Int
        switch match {
        case .exact: base = 10
        case .close: base = 6
        case .synonym: base = 6
        case .wrong, .empty: return 0
        }
        return max(2, base - 2 * hints)
    }

    // Szinonimák: elvárt találatonként 5, további helyes szinonimánként 3 (bónusz).
    static let synonymHit = 5
    static let synonymExtra = 3

    static func synonyms(hits: Int, extra: Int, expected: Int) -> (points: Int, max: Int) {
        (hits * synonymHit + extra * synonymExtra, expected * synonymHit)
    }

    // Hiányzó szó: ugyanúgy, mint az előhívás (pontos 10, kis eltérés 6, segítségenként −2).
    static let clozeMax = recallMax

    // Mit jelent?: elsőre 10, másodikra 4, utána 0.
    static let meaningMax = 10

    static func meaning(wrongTries: Int) -> Int {
        switch wrongTries {
        case 0: return 10
        case 1: return 4
        default: return 0
        }
    }

    // Kakukktojás (bemelegítés): helyes válaszonként 2.
    static let oddOneOutHit = 2

    // Memóriajáték: páronként 10, a párok számán felüli lépésenként −2, legalább páronként 3.
    static func memory(pairs: Int, moves: Int) -> Int {
        let penalty = max(0, moves - pairs) * 2
        return max(pairs * 3, pairs * 10 - penalty)
    }

    static func memoryMax(pairs: Int) -> Int { pairs * 10 }

    /// Szinonimagyűjtésnél ajánlott értékelés az arány alapján.
    static func suggestedRating(ratio: Double) -> Rating {
        switch ratio {
        case ..<0.01: return .again
        case ..<0.4: return .hard
        case ..<0.8: return .good
        default: return .easy
        }
    }
}

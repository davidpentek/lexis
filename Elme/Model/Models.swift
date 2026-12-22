import Foundation
import SwiftData

// MARK: - Enums

enum ItemKind: String, Codable, CaseIterable, Identifiable {
    case word, concept, expression
    /// Régi (v0.1) névkártyák. Már nem jelennek meg, csak az adatbázis-kompatibilitás miatt maradt.
    case person

    var id: String { rawValue }

    var label: String {
        switch self {
        case .word: return "Szó"
        case .concept: return "Fogalom"
        case .expression: return "Kifejezés"
        case .person: return "Név"
        }
    }
}

enum CardKind: String, Codable, CaseIterable {
    /// Meghatározásból a szó / fogalom / kifejezés.
    case recall
    /// Szinonimagyűjtés: minél több rokon értelmű szó, pontozva.
    case synonyms
    /// Mondd másképp: egyszerű mondat átírása a célszóval.
    case rephrase
    /// Régi névkártyák (v0.1), már nem ütemezzük őket.
    case faceToName
    case nameToContext

    /// Ezek a kártyák számítanak "új anyagnak" az első megjelenéskor.
    var isIntroductory: Bool { self == .recall }
    var isLegacy: Bool { self == .faceToName || self == .nameToContext }

    var task: TaskType {
        switch self {
        case .recall, .faceToName, .nameToContext: return .recall
        case .synonyms: return .synonyms
        case .rephrase: return .rephrase
        }
    }
}

/// Melyik feladat jön egy kártya ismétlésekor.
enum CardTask: String {
    /// Meghatározásból a szó.
    case recall
    /// Rokon értelmű szavak gyűjtése.
    case synonyms
    /// Hiányzó szó egy mondatban.
    case cloze
    /// Mit jelent? A szóhoz a jó jelentés 4 közül.
    case meaning

    var taskType: TaskType {
        switch self {
        case .recall: return .recall
        case .synonyms: return .synonyms
        case .cloze: return .cloze
        case .meaning: return .meaning
        }
    }
}

/// Feladattípus a pontozáshoz és a statisztikához.
enum TaskType: String, Codable, CaseIterable, Identifiable {
    /// A `rephrase` csak a régi naplók miatt maradt (v0.7 óta nincs ilyen feladat).
    case recall, synonyms, cloze, meaning, rephrase, fluency, memory

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recall: return "Előhívás"
        case .synonyms: return "Szinonimák"
        case .cloze: return "Hiányzó szó"
        case .meaning: return "Mit jelent?"
        case .rephrase: return "Mondd másképp"
        case .fluency: return "Bemelegítés"
        case .memory: return "Memóriajáték"
        }
    }
}

enum CardState: Int, Codable {
    case new = 0, learning = 1, review = 2, relearning = 3
}

enum Module: String, CaseIterable, Identifiable {
    case vocabulary, concept, expressions, names

    var id: String { rawValue }

    /// A Haladás képernyőn megjelenő modulok.
    static let active: [Module] = [.vocabulary, .expressions, .concept]

    var label: String {
        switch self {
        case .vocabulary: return "Szókincs"
        case .concept: return "Fogalmak"
        case .expressions: return "Kifejezések"
        case .names: return "Nevek"
        }
    }
}

// MARK: - Item

@Model
final class Item {
    var id: UUID = UUID()
    var kindRaw: String = ItemKind.word.rawValue
    /// A szó, fogalom vagy kifejezés.
    var term: String = ""
    var definition: String = ""
    var synonyms: [String] = []
    var example: String = ""
    /// v0.7 óta: a "Hiányzó szó" feladat AI-val készült mondata (benne a szóval). Régebben a "Mondd másképp"
    /// kiinduló mondata volt (a szó nélkül) – ezért használat előtt mindig ellenőrizzük, hogy benne van-e a szó.
    var plainSentence: String = ""
    /// saját / kezdő / szótár / hallott
    var source: String = "saját"
    var createdAt: Date = Date()
    /// Kifejezésnél: hol hallottad (pl. "meeting, Anna mondta").
    var heardIn: String = ""

    // Régi (v0.1) személy mezők
    var place: String = ""
    var metAt: Date? = nil
    var trait: String = ""
    var association: String = ""
    @Attribute(.externalStorage) var photo: Data? = nil

    @Relationship(deleteRule: .cascade, inverse: \Card.item)
    var cards: [Card] = []

    init(kind: ItemKind, term: String, definition: String = "", synonyms: [String] = [],
         example: String = "", plainSentence: String = "", source: String = "saját") {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.term = term
        self.definition = definition
        self.synonyms = synonyms
        self.example = example
        self.plainSentence = plainSentence
        self.source = source
        self.createdAt = Date()
    }

    var kind: ItemKind {
        get { ItemKind(rawValue: kindRaw) ?? .word }
        set { kindRaw = newValue.rawValue }
    }

    var module: Module {
        switch kind {
        case .word: return .vocabulary
        case .concept: return .concept
        case .expression: return .expressions
        case .person: return .names
        }
    }

    /// Van-e már jelentése (a gyorsan felírt kifejezéseknél még hiányozhat).
    var isComplete: Bool { !definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// v0.5-től minden elemnek egyetlen ütemezése (kártyája) van; az ismétlés feladata váltakozik.
    var requiredCardKinds: [CardKind] {
        guard isComplete, kind != .person else { return [] }
        return [.recall]
    }

    /// Van-e mit gyűjteni a szinonimagyűjtésben.
    var hasSynonyms: Bool {
        !synonyms.isEmpty || !Thesaurus.shared.allSynonyms(for: term).isEmpty
    }

    /// A szó egyetlen ütemező kártyája.
    var mainCard: Card? { cards.first { $0.kind == .recall } }

    /// Létrehozza a hiányzó kártyát. Az új elem azonnal "új anyag".
    func ensureCards(in context: ModelContext) {
        let existing = Set(cards.map { $0.kindRaw })
        for kind in requiredCardKinds where !existing.contains(kind.rawValue) {
            let card = Card(kind: kind, due: Date())
            context.insert(card)
            card.item = self
        }
    }
}

// MARK: - Card

@Model
final class Card {
    var id: UUID = UUID()
    var kindRaw: String = CardKind.recall.rawValue
    var item: Item?

    // FSRS állapot
    var stability: Double = 0
    var difficulty: Double = 0
    var due: Date = Date()
    var lastReview: Date? = nil
    var reps: Int = 0
    var lapses: Int = 0
    var stateRaw: Int = CardState.new.rawValue

    @Relationship(deleteRule: .cascade, inverse: \ReviewLog.card)
    var logs: [ReviewLog] = []

    init(kind: CardKind, due: Date = Date()) {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.due = due
    }

    var kind: CardKind {
        get { CardKind(rawValue: kindRaw) ?? .recall }
        set { kindRaw = newValue.rawValue }
    }

    var state: CardState {
        get { CardState(rawValue: stateRaw) ?? .new }
        set { stateRaw = newValue.rawValue }
    }

    var module: Module { item?.module ?? .vocabulary }

    /// Ütemezhető-e: az elem fő kártyája, az elem kész, és nem régi névkártya.
    /// (A v0.2–0.4-es külön szinonima- és Mondd másképp kártyák inaktívak, a naplójuk megmarad.)
    var isActive: Bool {
        guard let item, kind == .recall, item.kind != .person else { return false }
        return item.isComplete
    }

    /// Legalább 3 hetes stabilitás: "stabil" elem a Haladás képernyőn.
    var isStable: Bool { state == .review && stability >= 21 }
}

// MARK: - ReviewLog

@Model
final class ReviewLog {
    var id: UUID = UUID()
    var date: Date = Date()
    var rating: Int = 3
    var durationMs: Int = 0
    var hintLevel: Int = 0
    var answer: String = ""
    var moduleRaw: String = Module.vocabulary.rawValue
    var card: Card?

    // Pontozás (v0.2)
    var taskRaw: String = TaskType.recall.rawValue
    var points: Int = 0
    var maxPoints: Int = 0
    /// Szinonimagyűjtésnél: eltalált / elvárt.
    var hits: Int = 0
    var total: Int = 0

    init(rating: Int, durationMs: Int, hintLevel: Int, answer: String, module: Module) {
        self.id = UUID()
        self.date = Date()
        self.rating = rating
        self.durationMs = durationMs
        self.hintLevel = hintLevel
        self.answer = answer
        self.moduleRaw = module.rawValue
    }

    var module: Module { Module(rawValue: moduleRaw) ?? .vocabulary }
    var task: TaskType { TaskType(rawValue: taskRaw) ?? .recall }
}

// MARK: - FluencyRun

@Model
final class FluencyRun {
    var id: UUID = UUID()
    var date: Date = Date()
    var prompt: String = ""
    var count: Int = 0
    var words: [String] = []
    /// A bemelegítő feladat típusa (WarmupKind); a v0.6 előtti futásoknál üres.
    var kindRaw: String = ""

    init(prompt: String, words: [String], kind: String = "") {
        self.id = UUID()
        self.date = Date()
        self.prompt = prompt
        self.words = words
        self.count = words.count
        self.kindRaw = kind
    }
}

// MARK: - GameRun (memóriajáték)

@Model
final class GameRun {
    var id: UUID = UUID()
    var date: Date = Date()
    var modeRaw: String = "words"
    var pairs: Int = 0
    var moves: Int = 0
    var seconds: Int = 0
    var points: Int = 0

    init(mode: MemoryMode, pairs: Int, moves: Int, seconds: Int, points: Int) {
        self.id = UUID()
        self.date = Date()
        self.modeRaw = mode.rawValue
        self.pairs = pairs
        self.moves = moves
        self.seconds = seconds
        self.points = points
    }

    var mode: MemoryMode { MemoryMode(rawValue: modeRaw) ?? .words }
}

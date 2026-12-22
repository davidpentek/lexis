import Foundation
import SwiftData

/// Gondoskodik róla, hogy mindig legyen gyakorolatlan új szó.
/// A szavakat a beépített szinonimaszótárból választja véletlenszerűen; a jelentést és a mondatokat
/// az AI írja hozzá (és kiszűri, amit nem érdemes gyakorolni). Csak AI-kulcs nélkül jön a jelentés
/// a Wikiszótárból; ha van kulcs, de az AI épp nem válaszol, inkább később újrapróbálja.
enum WordSupply {
    /// Egyszerre ennyi új szót próbál felvenni.
    static let batchSize = 15
    /// Egy AI-kérésben ennyi szó megy (nagyobb adagnál a válasz csonka lehet).
    static let aiChunk = 10
    /// Ha ennél kevesebb napnyi új szó van készleten, utántölt.
    static let reserveDays = 3
    /// Sikeres utántöltés után ennyi ideig nem próbálkozik újra magától.
    static let cooldown: TimeInterval = 6 * 3600
    /// Ha az AI nem válaszolt, ennyi idő múlva próbálja újra.
    static let retryAfterFailure: TimeInterval = 30 * 60

    static let wiktionarySource = "szótár + Wikiszótár"
    static let aiSource = "szótár + AI"

    struct Report {
        var added = 0
        var candidates = 0
        var filtered = 0
        var source = ""
        var aiUnavailable = false

        var message: String {
            if aiUnavailable {
                return "Az AI most nem válaszolt, ezért nem vettem fel új szót. Később magától újrapróbálom."
            }
            if added == 0 && candidates == 0 { return "Nem találtam új jelölt szót a szótárban." }
            if added == 0 { return "\(candidates) szót néztem meg, de egyik sem volt megfelelő. Próbáld újra." }
            var text = "\(added) új szó került a pakliba (\(source))."
            if filtered > 0 { text += " \(filtered) szó kimaradt (túl köznapi, elavult, szakszó vagy hiányos jelentés)." }
            return text
        }
    }

    /// Gyakorolatlan (még egyszer sem látott) szavak, fogalmak és kifejezések száma.
    static func unseenCount(in context: ModelContext) -> Int {
        let cards = (try? context.fetch(FetchDescriptor<Card>())) ?? []
        return cards.filter { SessionPlanner.isNew($0) }.count
    }

    private static func markAttempt(success: Bool) {
        // Sikertelen AI-kérés után hamarabb próbálkozik újra.
        let stamp = success ? Date().timeIntervalSince1970
                            : Date().timeIntervalSince1970 - cooldown + retryAfterFailure
        UserDefaults.standard.set(stamp, forKey: SettingsKey.lastWordGeneration)
    }

    /// A háttérben hívható: ha kevés az új szó, utántölt.
    @MainActor
    static func topUpIfNeeded(in context: ModelContext, dailyNew: Int) async {
        let last = UserDefaults.standard.double(forKey: SettingsKey.lastWordGeneration)
        guard Date().timeIntervalSince1970 - last > cooldown else { return }
        guard unseenCount(in: context) < dailyNew * reserveDays else { return }
        markAttempt(success: true)
        _ = await generate(count: batchSize, in: context)
    }

    /// Felvesz legfeljebb `count` új szót a szótárból.
    @MainActor
    static func generate(count: Int, in context: ModelContext) async -> Report {
        let items = (try? context.fetch(FetchDescriptor<Item>())) ?? []
        var excluded = Set(items.map { TextTools.normalize($0.term) })
        var report = Report()

        // 1. Van AI-kulcs: kis adagokban az AI írja a jelentést és szűr. Nincs csendes váltás Wikiszótárra.
        if let client = try? AIClient.fromSettings() {
            report.source = "AI-val kiegészítve"
            var failures = 0
            var attempts = 0
            while report.added < count && attempts < 4 {
                attempts += 1
                let batch = Thesaurus.shared.practiceCandidates(count: aiChunk, excluding: excluded)
                guard !batch.isEmpty else { break }
                excluded.formUnion(batch)
                report.candidates += batch.count

                let described = try? await client.describeWords(batch)
                guard let described else {
                    failures += 1
                    continue
                }
                var seen = Set<String>()
                for word in described {
                    let term = TextTools.normalize(word.term)
                    guard batch.contains(term), seen.insert(term).inserted else { continue }
                    let definition = (word.definition ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard word.keep != false, DefinitionCheck.isValid(definition, for: term) else {
                        report.filtered += 1
                        continue
                    }
                    guard report.added < count else { break }
                    insert(term: term, definition: definition, synonyms: word.synonyms ?? [],
                           example: word.example ?? "", plain: word.plainSentence ?? "",
                           source: aiSource, in: context)
                    report.added += 1
                }
            }
            if report.added == 0 && failures > 0 {
                report.aiUnavailable = true
                markAttempt(success: false)
            } else {
                markAttempt(success: true)
            }
            try? context.save()
            return report
        }

        // 2. Nincs AI-kulcs: jelentés a Wikiszótárból, ellenőrizve. Hosszabb, több szinonimájú szavakat választunk.
        report.source = "jelentés a Wikiszótárból"
        let candidates = Thesaurus.shared.practiceCandidates(count: count * 3, excluding: excluded,
                                                             minLength: 6, minSynonyms: 4)
        report.candidates = candidates.count
        for term in candidates where report.added < count {
            guard let definition = await Wiktionary.firstDefinition(for: term) else {
                report.filtered += 1
                continue
            }
            let synonyms = Array(Thesaurus.shared.allSynonyms(for: term).map(Thesaurus.clean)
                .filter { Thesaurus.isPlainWord($0) }.prefix(4))
            insert(term: term, definition: definition, synonyms: synonyms, example: "", plain: "",
                   source: wiktionarySource, in: context)
            report.added += 1
        }
        markAttempt(success: true)
        try? context.save()
        return report
    }

    /// A Wikiszótárból felvett szavak javítása induláskor: AI-val újraírja a jelentésüket
    /// (a nem megfelelő, még nem gyakorolt szavakat törli); AI nélkül csak a hibás jelentésűeket törli.
    @MainActor
    static func repairWiktionaryWords(in context: ModelContext) async {
        let all = (try? context.fetch(FetchDescriptor<Item>())) ?? []
        let items = all.filter { $0.kind == .word && $0.source == wiktionarySource }
        guard !items.isEmpty else { return }

        func unseen(_ item: Item) -> Bool { (item.mainCard?.reps ?? 0) == 0 }

        guard let client = try? AIClient.fromSettings() else {
            for item in items where !DefinitionCheck.isValid(item.definition, for: item.term) {
                context.delete(item)
            }
            try? context.save()
            return
        }

        var index = 0
        while index < items.count {
            let chunk = Array(items[index..<min(index + aiChunk, items.count)])
            index += aiChunk
            let described = try? await client.describeWords(chunk.map(\.term))
            // Ha az AI most nem válaszol, a következő indításkor újra próbáljuk.
            guard let described else { return }
            for item in chunk {
                let term = TextTools.normalize(item.term)
                let answer = described.first { TextTools.normalize($0.term) == term }
                let definition = (answer?.definition ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let currentValid = DefinitionCheck.isValid(item.definition, for: item.term)

                if let answer, answer.keep != false, DefinitionCheck.isValid(definition, for: term) {
                    item.definition = definition
                    if let synonyms = answer.synonyms, !synonyms.isEmpty {
                        item.synonyms = synonyms.map { TextTools.normalize($0) }.filter { !$0.isEmpty }
                    }
                    item.example = answer.example ?? item.example
                    item.plainSentence = answer.plainSentence ?? item.plainSentence
                    item.source = aiSource
                } else if (answer?.keep == false && unseen(item)) || !currentValid {
                    context.delete(item)
                }
            }
            try? context.save()
        }
    }

    @MainActor
    private static func insert(term: String, definition: String, synonyms: [String], example: String,
                               plain: String, source: String, in context: ModelContext) {
        let item = Item(kind: .word, term: term, definition: definition,
                        synonyms: synonyms.map { TextTools.normalize($0) }.filter { !$0.isEmpty },
                        example: example, plainSentence: plain, source: source)
        context.insert(item)
        item.ensureCards(in: context)
    }
}

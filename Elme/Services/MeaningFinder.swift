import Foundation

/// Jelentés automatikus keresése: AI-val, ha van kulcs, különben (vagy hiba esetén) a Wikiszótárból.
enum MeaningFinder {
    struct Found {
        let definition: String
        let synonyms: [String]
        let example: String
        let plainSentence: String
        /// "AI" vagy "Wikiszótár"
        let source: String
    }

    static func find(term: String, kind: ItemKind) async -> Found? {
        if let client = try? AIClient.fromSettings(),
           let fill = try? await client.fill(term: term, kind: kind),
           !fill.definition.isEmpty {
            return Found(definition: fill.definition, synonyms: fill.synonyms, example: fill.example,
                         plainSentence: fill.plainSentence ?? "", source: "AI")
        }
        if let definition = await Wiktionary.firstDefinition(for: term) {
            let synonyms = Array(Thesaurus.shared.allSynonyms(for: term).map(Thesaurus.clean).prefix(4))
            return Found(definition: definition, synonyms: synonyms, example: "", plainSentence: "",
                         source: "Wikiszótár")
        }
        return nil
    }
}

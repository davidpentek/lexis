import Foundation

/// Offline magyar szótár: ~79 ezer szótő (Magyar Ispell, MPL 2.0 / LGPL 3+)
/// és ~19 ezer címszó rokon értelmű szavai (Open Source Hungarian Thesaurus, Németh László, GPL 2).
/// Részletek: Resources/LICENSES.txt
final class Thesaurus {
    static let shared = Thesaurus()

    /// címszó → jelentések → szinonimák
    private(set) var entries: [String: [[String]]] = [:]
    /// Rendezett szólista a kereséshez.
    private(set) var words: [String] = []
    private var reverseIndex: [String: [String]]?
    private var wordSet: Set<String>?

    private init() {
        load()
    }

    private func load() {
        if let url = Bundle.main.url(forResource: "thesaurus", withExtension: "tsv"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            var dict: [String: [[String]]] = [:]
            dict.reserveCapacity(20_000)
            for line in text.split(separator: "\n") {
                let cols = line.split(separator: "\t")
                guard cols.count >= 2 else { continue }
                dict[String(cols[0])] = cols.dropFirst().map { sense in
                    sense.split(separator: "|").map(String.init)
                }
            }
            entries = dict
        }
        var list: [String] = []
        if let url = Bundle.main.url(forResource: "words", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            list = text.split(separator: "\n").map(String.init)
        }
        // A tezaurusz címszavai is legyenek kereshetők.
        let known = Set(list)
        for key in entries.keys where !known.contains(key) && key == key.lowercased() {
            list.append(key)
        }
        // A words.txt már rendezett; a keresés lineáris, így a pótolt címszavak sorrendje nem számít.
        words = list
    }

    // MARK: Lekérdezések

    func senses(for word: String) -> [[String]] {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries[key] ?? entries[key.lowercased()] ?? []
    }

    /// Az összes rokon értelmű szó, ismétlődés nélkül, a jelentések sorrendjében.
    func allSynonyms(for word: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for sense in senses(for: word) {
            for synonym in sense where seen.insert(Thesaurus.clean(synonym)).inserted {
                result.append(synonym)
            }
        }
        return result
    }

    /// Mely címszavaknál szerepel ez a szó szinonimaként ("fordított keresés").
    func appearsIn(_ word: String) -> [String] {
        if reverseIndex == nil {
            var index: [String: [String]] = [:]
            for (head, senses) in entries {
                for sense in senses {
                    for synonym in sense {
                        index[Thesaurus.clean(synonym), default: []].append(head)
                    }
                }
            }
            reverseIndex = index
        }
        let heads = reverseIndex?[Thesaurus.clean(word)] ?? []
        return Array(Set(heads)).sorted()
    }

    /// Szerepel-e a szó (szótőként) a szólistában vagy a szinonimaszótárban.
    /// Ragozott alakokat nem ismer fel, ezért a "nem ismert" nem jelenti azt, hogy hibás.
    func isKnownWord(_ word: String) -> Bool {
        if wordSet == nil { wordSet = Set(words) }
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return wordSet?.contains(key) == true || entries[key] != nil || !appearsIn(key).isEmpty
    }

    func contains(_ word: String) -> Bool {
        entries[word] != nil || entries[word.lowercased()] != nil
    }

    /// Előtag szerinti keresés; a pontos találat mindig elöl.
    func search(_ query: String, limit: Int = 60) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var result: [String] = []
        if words.contains(q) || entries[q] != nil { result.append(q) }
        for word in words where word != q && word.hasPrefix(q) {
            result.append(word)
            if result.count >= limit { break }
        }
        return result
    }

    /// Csak magyar kisbetűkből álló, egyszavas alak.
    static func isPlainWord(_ word: String) -> Bool {
        let letters = Set("aábcdeéfghiíjklmnoóöőpqrstuúüűvwxyz")
        return !word.isEmpty && word.allSatisfy { letters.contains($0) }
    }

    /// Gyakorlásra jelölt szavak: egyszavas szótári tő, adott hosszúságú, legalább `minSynonyms` szinonimával,
    /// és nincs az `excluding` halmazban. Véletlen sorrendben.
    func practiceCandidates(count: Int, excluding: Set<String>, minLength: Int = 5, maxLength: Int = 14,
                            minSynonyms: Int = 3) -> [String] {
        if wordSet == nil { wordSet = Set(words) }
        let known = wordSet ?? []
        var result: [String] = []
        for key in entries.keys.shuffled() {
            guard key.count >= minLength, key.count <= maxLength, Thesaurus.isPlainWord(key),
                  !excluding.contains(key), known.contains(key) else { continue }
            guard allSynonyms(for: key).filter({ Thesaurus.isPlainWord(Thesaurus.clean($0)) }).count >= minSynonyms
            else { continue }
            result.append(key)
            if result.count >= count { break }
        }
        return result
    }

    func randomHeadwords(_ count: Int, withSynonyms: Bool = true) -> [String] {
        let candidates = entries.keys.filter { key in
            key.count >= 4 && key.count <= 12 && !key.contains(" ") && key == key.lowercased()
        }
        return Array(candidates.shuffled().prefix(count))
    }

    /// Zárójeles megjegyzések ("(röv.)", "(kategória)") nélkül, kisbetűvel.
    static func clean(_ s: String) -> String {
        var text = s
        while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") {
            text.removeSubrange(open...close)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

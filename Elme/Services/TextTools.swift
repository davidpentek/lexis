import Foundation

enum AnswerMatch {
    case exact
    /// Csak ékezetben vagy kis elírásban tér el.
    case close
    /// Nem a keresett szó, de rokon értelmű vele (előhívásnál részpontot ér).
    case synonym
    case wrong
    case empty
}

enum TextTools {
    static let vowels = Set("aáeéiíoóöőuúüűAÁEÉIÍOÓÖŐUÚÜŰ")

    static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .punctuationCharacters)
            .lowercased(with: Locale(identifier: "hu_HU"))
            .replacingOccurrences(of: "  ", with: " ")
    }

    static func stripAccents(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "hu_HU"))
    }

    /// Magyarban a szótagszám = a magánhangzók száma.
    static func syllableCount(_ s: String) -> Int {
        s.filter { vowels.contains($0) }.count
    }

    static func match(answer: String, expected: String) -> AnswerMatch {
        let a = normalize(answer)
        let e = normalize(expected)
        guard !a.isEmpty else { return .empty }
        if a == e { return .exact }
        if stripAccents(a) == stripAccents(e) { return .close }
        if e.count >= 6 && levenshtein(stripAccents(a), stripAccents(e)) <= 1 { return .close }
        return .wrong
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count)
        var current = Array(repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[y.count]
    }

    /// Vesszővel elválasztott lista → tömb.
    static func list(from text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func sameDay(_ a: Date, _ b: Date) -> Bool {
        Calendar.current.isDate(a, inSameDayAs: b)
    }
}

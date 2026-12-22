import Foundation

/// Egy mondat, amelyből a gyakorolt szó ki van takarva.
struct ClozeSentence: Equatable {
    /// A mondat a hiány előtt.
    let before: String
    /// A mondat a hiány után (a ragot is ide tesszük, ha a szó alapalakja teljesen benne van).
    let after: String
    /// A mondatban szereplő teljes alak (pl. „rejtekhelyére”).
    let hiddenForm: String
    /// A ténylegesen kitakart rész (pl. „rejtekhely”, ha a rag az `after` elején maradt).
    let gap: String
}

enum Cloze {

    /// A szó töve az egyezéshez: ékezet nélkül, kisbetűvel; az -ik végű igéknél az -ik nélkül,
    /// egyébként a hosszabb szavaknál az utolsó betű nélkül (alma → alm…, hogy az „almát” is megtalálja).
    static func stem(of term: String) -> String {
        let folded = TextTools.stripAccents(TextTools.normalize(term))
        if folded.hasSuffix("ik") && folded.count >= 5 { return String(folded.dropLast(2)) }
        if folded.count >= 5 { return String(folded.dropLast()) }
        return folded
    }

    /// Kitakarja a szót a mondatból. Nil, ha a szó (vagy ragozott alakja) nincs a mondatban,
    /// vagy ha a szó több szóból áll.
    static func make(term: String, sentence: String) -> ClozeSentence? {
        let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTerm.isEmpty, !cleanTerm.contains(" "), !sentence.isEmpty else { return nil }
        let stem = stem(of: cleanTerm)
        guard stem.count >= 3 else { return nil }
        let foldedTerm = TextTools.stripAccents(TextTools.normalize(cleanTerm))

        // Szavak keresése a mondatban (betűk sorozata).
        var index = sentence.startIndex
        while index < sentence.endIndex {
            guard sentence[index].isLetter else {
                index = sentence.index(after: index)
                continue
            }
            var end = index
            while end < sentence.endIndex && (sentence[end].isLetter || sentence[end] == "-") {
                end = sentence.index(after: end)
            }
            let token = String(sentence[index..<end])
            let foldedToken = TextTools.stripAccents(token.lowercased())
            if foldedToken.hasPrefix(stem) && token.count <= cleanTerm.count + 8 {
                let before = String(sentence[..<index])
                var after = String(sentence[end...])
                var gap = token
                // Ha a teljes alapalak benne van, a ragot meghagyjuk segítségnek („_____ére”).
                if foldedToken.hasPrefix(foldedTerm) && token.count > cleanTerm.count {
                    gap = String(token.prefix(cleanTerm.count))
                    after = String(token.dropFirst(cleanTerm.count)) + after
                }
                return ClozeSentence(before: before, after: after, hiddenForm: token, gap: gap)
            }
            index = end
        }
        return nil
    }

    /// Van-e már kész mondat a szóhoz (a példamondat vagy egy korábban generált mondat).
    static func storedSentence(for item: Item) -> ClozeSentence? {
        if let cloze = make(term: item.term, sentence: item.example) { return cloze }
        return make(term: item.term, sentence: item.plainSentence)
    }
}

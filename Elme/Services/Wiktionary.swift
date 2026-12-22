import Foundation

/// Meghatározás a magyar Wikiszótárból (hu.wiktionary.org).
/// A jelentést a szócikk forrásából (wikitext) olvassa: csak a számozott jelentéssorokat ("# …") veszi,
/// a nyelvtani adatokat, a szóeredetet, a példákat és a sablonüzeneteket nem.
/// A tartalom CC BY-SA 4.0 licencű; az app a forrást és a teljes oldal linkjét is mutatja.
enum Wiktionary {
    static func pageURL(for word: String) -> URL? {
        let title = word.replacingOccurrences(of: " ", with: "_")
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://hu.wiktionary.org/wiki/\(encoded)")
    }

    // MARK: Jelentés (felvételhez)

    /// Az első érvényes jelentés (lásd DefinitionCheck), vagy nil. Kipróbálja az eredeti és a kisbetűs alakot is.
    static func firstDefinition(for term: String) async -> String? {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        var variants = [trimmed]
        if trimmed.lowercased() != trimmed { variants.append(trimmed.lowercased()) }
        for variant in variants {
            let source = try? await wikitext(for: variant)
            guard let source else { continue }
            for line in definitionLines(inWikitext: source) where DefinitionCheck.isValid(line, for: trimmed) {
                return line
            }
        }
        return nil
    }

    /// A szócikk forrása, vagy nil, ha nincs ilyen szócikk.
    static func wikitext(for word: String) async throws -> String? {
        var components = URLComponents(string: "https://hu.wiktionary.org/w/api.php")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "parse"),
            URLQueryItem(name: "page", value: word),
            URLQueryItem(name: "prop", value: "wikitext"),
            URLQueryItem(name: "redirects", value: "1"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2")
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Lexis/0.6 (personal iOS app)", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: request)
        struct ParseResponse: Decodable {
            struct Parse: Decodable { let wikitext: String? }
            let parse: Parse?
        }
        return try JSONDecoder().decode(ParseResponse.self, from: data).parse?.wikitext
    }

    /// A jelentéssorok tisztított szövege, sorrendben. Ha van "Magyar" szakasz, csak abból.
    static func definitionLines(inWikitext text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { isHeading($0) && $0.localizedCaseInsensitiveContains("magyar") }) {
            let level = headingLevel(lines[start])
            lines = Array(lines[(start + 1)...])
            if let end = lines.firstIndex(where: { isHeading($0) && headingLevel($0) <= level }) {
                lines = Array(lines[..<end])
            }
        }
        var result: [String] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("#") else { continue }
            // "#:" és "#*" példák / idézetek, nem jelentések.
            let marker = line.prefix { $0 == "#" || $0 == ":" || $0 == "*" }
            guard !marker.contains(":"), !marker.contains("*") else { continue }
            let body = cleanWikitext(String(line.dropFirst(marker.count)))
            if !body.isEmpty { result.append(body) }
        }
        return result
    }

    private static func isHeading(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("=") && t.hasSuffix("=") && t.count > 2
    }

    private static func headingLevel(_ line: String) -> Int {
        line.trimmingCharacters(in: .whitespaces).prefix { $0 == "=" }.count
    }

    /// Wiki-jelölések eltávolítása: sablonok, hivatkozások, kiemelések, HTML.
    static func cleanWikitext(_ input: String) -> String {
        var s = input
        // <ref>…</ref> és egyéb HTML-címkék
        s = s.replacingOccurrences(of: "<ref[^>]*>.*?</ref>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // Sablonok {{…}} (egymásba ágyazva is): belülről kifelé
        var previous = ""
        while previous != s {
            previous = s
            s = s.replacingOccurrences(of: "\\{\\{[^{}]*\\}\\}", with: "", options: .regularExpression)
        }
        // [[cél|szöveg]] → szöveg, [[szöveg]] → szöveg
        s = s.replacingOccurrences(of: "\\[\\[[^\\]|]*\\|([^\\]]*)\\]\\]", with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\[\\[([^\\]]*)\\]\\]", with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: "'''", with: "")
        s = s.replacingOccurrences(of: "''", with: "")
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:–-").union(.whitespaces))
    }

    // MARK: Szöveges kivonat (a Szótár képernyőhöz)

    /// A szócikk "Magyar" részének szöveges kivonata megjelenítéshez, vagy nil, ha nincs ilyen szócikk.
    static func extract(for word: String) async throws -> String? {
        var components = URLComponents(string: "https://hu.wiktionary.org/w/api.php")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "prop", value: "extracts"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exsectionformat", value: "plain"),
            URLQueryItem(name: "redirects", value: "1"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "titles", value: word)
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Lexis/0.6 (personal iOS app)", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: request)
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let page = response.query?.pages.first, page.missing != true,
              let text = page.extract, !text.isEmpty else { return nil }
        return clean(text)
    }

    /// Csak a magyar szakasz, az üres és a kiejtési sorok nélkül, legfeljebb ~1500 karakter.
    static func clean(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if let start = lines.firstIndex(where: { $0 == "Magyar" }) {
            lines = Array(lines[(start + 1)...])
            let languages: Set<String> = ["Angol", "Német", "Francia", "Olasz", "Spanyol", "Latin", "Orosz",
                                          "Lengyel", "Finn", "Észt", "Holland", "Svéd", "Cseh", "Szlovák",
                                          "Román", "Portugál", "Horvát", "Szerb", "Török", "Eszperantó"]
            if let end = lines.firstIndex(where: { languages.contains($0) }) {
                lines = Array(lines[..<end])
            }
        }
        let skipped: Set<String> = ["Kiejtés", "Elválasztás", "Etimológia", "Fordítások", "Lásd még", "Források"]
        let kept = lines.filter { line in
            !line.isEmpty && !skipped.contains(line) && !line.hasPrefix("IPA") && !line.hasPrefix("Kiejtés")
        }
        var result = kept.joined(separator: "\n")
        if result.count > 1500 {
            result = String(result.prefix(1500)) + "…"
        }
        return result
    }

    private struct Response: Decodable {
        struct Query: Decodable { let pages: [Page] }
        struct Page: Decodable {
            let title: String?
            let missing: Bool?
            let extract: String?
        }
        let query: Query?
    }
}

/// Használható-e egy szöveg egy szó meghatározásaként a "Melyik szó illik ide?" feladatban.
enum DefinitionCheck {
    private static let badPhrases = [
        "nincs megadva", "definíció", "fordítása", "fordítást", "középfok", "felsőfok", "ide mutató", "hivatkozás",
        "szófaj", "ragozás", "etimológia", "kiejtés", "elválasztás", "lásd még", "egyes szám", "többes szám",
        "tárgyeset", "jelen idő", "múlt idő", "szócikk", "wikipédia"
    ]

    static func isValid(_ definition: String, for term: String) -> Bool {
        let text = definition.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        // Hossz: legalább pár szó, de ne lexikoncikk.
        guard text.count >= 10, text.count <= 200, text.split(separator: " ").count >= 2 else { return false }
        // Sablonüzenetek, nyelvtani és szóeredeti sorok.
        guard !badPhrases.contains(where: { lower.contains($0) }) else { return false }
        guard !text.contains("+"), !text.contains("{"), !text.contains("["), !text.contains("|") else { return false }
        // Ne árulja el a megoldást: se a szó, se a töve ne szerepeljen benne.
        let word = TextTools.normalize(term)
        guard !word.isEmpty else { return true }
        let folded = TextTools.stripAccents(lower)
        if folded.contains(TextTools.stripAccents(word)) { return false }
        if word.count >= 6 {
            let stem = TextTools.stripAccents(String(word.prefix(max(4, word.count - 3))))
            let tokens = folded.components(separatedBy: CharacterSet.letters.inverted)
            if tokens.contains(where: { $0.hasPrefix(stem) }) { return false }
        }
        return true
    }
}

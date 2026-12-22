import Foundation

/// Az AI-hívások hibái, magyar üzenettel. (A név történeti okból ClaudeError.)
enum ClaudeError: LocalizedError {
    case missingKey
    case http(Int, String)
    case network
    case badResponse

    /// Ideiglenes túlterhelés vagy keretkorlát: érdemes újrapróbálni, vagy másik modellt kérni.
    var isBusy: Bool {
        if case .http(let code, _) = self { return [429, 500, 502, 503, 504, 529].contains(code) }
        return false
    }

    /// A modell nem létezik vagy nem érhető el: másik modellel érdemes próbálkozni.
    var isModelUnavailable: Bool {
        if case .http(let code, _) = self { return code == 404 }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Nincs megadva AI-kulcs a Beállításokban."
        case .network:
            return "Nincs internetkapcsolat, vagy az AI-szolgáltatás nem érhető el."
        case .badResponse:
            return "Az AI válasza nem volt értelmezhető. Próbáld újra."
        case .http(let code, let message):
            switch code {
            case 400: return "Az AI nem tudta feldolgozni a kérést (400). \(message)"
            case 401, 403: return "A kulcs érvénytelen, vagy nincs hozzá jogosultság. Ellenőrizd a Beállításokban."
            case 404: return "Ez a modell nem érhető el. Válassz másikat a modellek listájából."
            case 429: return "Elérted az ingyenes keret korlátját (túl sok kérés). Próbáld újra pár perc múlva."
            case 500, 502, 503, 504, 529: return "Az AI-szolgáltatás most túlterhelt. Próbáld újra pár perc múlva."
            default: return "AI-hiba (\(code)): \(message)"
            }
        }
    }
}

struct RephraseFeedback: Decodable {
    let feedback: String
    let rating: Int
}

struct SynonymJudgement: Decodable {
    let word: String
    let fits: Bool
    let note: String?
}

struct SynonymJudgementList: Decodable {
    let results: [SynonymJudgement]
}

struct GeneratedWord: Decodable {
    let term: String
    /// Szótárból választott szavaknál: érdemes-e gyakorolni (nem túl köznapi, nem elavult, nem szakszó).
    let keep: Bool?
    let definition: String?
    let synonyms: [String]?
    let example: String?
    let plainSentence: String?
}

struct GeneratedWordList: Decodable {
    let words: [GeneratedWord]
}

struct WordFill: Decodable {
    let definition: String
    let synonyms: [String]
    let example: String
    let plainSentence: String?
}

/// Melyik AI szolgáltató ellenőrizzen. A Gemini ingyenes kerettel is használható.
enum AIProvider: String, CaseIterable, Identifiable {
    case gemini, claude

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gemini: return "Google Gemini (ingyenes keret)"
        case .claude: return "Claude (Anthropic API)"
        }
    }

    var shortLabel: String { self == .gemini ? "Gemini" : "Claude" }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.1-flash-lite"
        case .claude: return "claude-sonnet-5-5"
        }
    }

    var keyAccount: String { self == .gemini ? "gemini-api-key" : "claude-api-key" }
    var modelSettingKey: String { self == .gemini ? SettingsKey.geminiModel : SettingsKey.claudeModel }
    var keyPlaceholder: String { self == .gemini ? "AIza…" : "sk-ant-…" }
    var keyHelpURL: URL {
        URL(string: self == .gemini ? "https://aistudio.google.com/apikey" : "https://console.anthropic.com/settings/keys")!
    }

    static var current: AIProvider {
        AIProvider(rawValue: UserDefaults.standard.string(forKey: SettingsKey.aiProvider) ?? "") ?? .gemini
    }
}

/// A kulcshoz elérhető Gemini-modellek (a Google-tól lekérve, a telefonon tárolva),
/// és a tartaléksorrend túlterhelés esetére.
enum GeminiModels {
    /// Ha még nincs lekért lista, ezekkel próbálkozik.
    static let builtIn = ["gemini-3.1-flash-lite"]

    static var cached: [String] {
        UserDefaults.standard.stringArray(forKey: SettingsKey.geminiModelList) ?? []
    }

    /// Lekéri a szöveggenerálásra alkalmas modelleket, és elmenti a listát.
    static func fetch(apiKey: String) async throws -> [String] {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000") else {
            throw ClaudeError.badResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let data = try await AIClient.send(request)

        struct ModelList: Decodable {
            struct Model: Decodable {
                let name: String
                let supportedGenerationMethods: [String]?
            }
            let models: [Model]?
        }
        let excluded = ["embedding", "tts", "image", "aqa", "live", "audio", "computer-use", "robotics", "veo", "imagen"]
        let names = (try JSONDecoder().decode(ModelList.self, from: data).models ?? [])
            .filter { $0.supportedGenerationMethods?.contains("generateContent") ?? false }
            .map { $0.name.replacingOccurrences(of: "models/", with: "") }
            .filter { name in
                (name.hasPrefix("gemini") || name.hasPrefix("gemma"))
                    && !excluded.contains { name.contains($0) }
            }
        let sorted = names.sorted { rank($0) == rank($1) ? $0 > $1 : rank($0) < rank($1) }
        UserDefaults.standard.set(sorted, forKey: SettingsKey.geminiModelList)
        return sorted
    }

    /// Kisebb = előrébb a tartaléksorrendben: stabil lite → stabil flash → előzetes → gemma → pro.
    static func rank(_ name: String) -> Int {
        let preview = name.contains("preview") || name.contains("exp")
        var base: Int
        if name.contains("flash-lite") { base = 0 }
        else if name.contains("flash") { base = 1 }
        else if name.hasPrefix("gemma") { base = 3 }
        else { base = 4 }
        if preview { base += 2 }
        return base
    }

    /// A kiválasztott modell, utána legfeljebb két tartalék.
    static func chain(preferred: String) -> [String] {
        var list = [preferred]
        let pool = (cached.isEmpty ? builtIn : cached).sorted { rank($0) == rank($1) ? $0 > $1 : rank($0) < rank($1) }
        for name in pool where !list.contains(name) {
            list.append(name)
            if list.count >= 3 { break }
        }
        return list
    }
}

/// AI kliens: ugyanazok a feladatok Geminivel vagy Claude-dal.
/// (A fájl neve történeti okból ClaudeClient.swift.)
struct AIClient {
    let provider: AIProvider
    let apiKey: String
    let model: String

    /// Melyik modell válaszolt legutóbb (tartalék modellre váltásnál eltérhet a beállítottól).
    static var lastUsedModel: String?

    /// Van-e beállított kulcs a kiválasztott szolgáltatóhoz.
    static var isConfigured: Bool { Keychain.load(account: AIProvider.current.keyAccount) != nil }

    /// A Beállításokban kiválasztott szolgáltatóval, kulccsal és modellel.
    static func fromSettings() throws -> AIClient {
        let provider = AIProvider.current
        guard let key = Keychain.load(account: provider.keyAccount) else { throw ClaudeError.missingKey }
        let stored = UserDefaults.standard.string(forKey: provider.modelSettingKey) ?? ""
        let model = stored.trimmingCharacters(in: .whitespaces).isEmpty ? provider.defaultModel : stored
        return AIClient(provider: provider, apiKey: key, model: model)
    }

    // MARK: Alap hívás (újrapróbálással és tartalék modellel)

    func complete(system: String, prompt: String, maxTokens: Int = 500, json: Bool = false) async throws -> String {
        switch provider {
        case .claude:
            let text = try await withRetry {
                try await completeClaude(system: system, prompt: prompt, maxTokens: maxTokens)
            }
            Self.lastUsedModel = model
            return text
        case .gemini:
            var lastError: Error = ClaudeError.badResponse
            for candidate in GeminiModels.chain(preferred: model) {
                do {
                    let text = try await withRetry {
                        try await completeGemini(model: candidate, system: system, prompt: prompt,
                                                 maxTokens: maxTokens, json: json)
                    }
                    Self.lastUsedModel = candidate
                    return text
                } catch let error as ClaudeError where error.isBusy || error.isModelUnavailable {
                    lastError = error
                    continue
                }
            }
            throw lastError
        }
    }

    /// Túlterhelésnél (503, 429…) kétszer újrapróbálja, egyre hosszabb szünettel.
    private func withRetry<T>(_ operation: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await operation()
            } catch let error as ClaudeError where error.isBusy && attempt < 2 {
                attempt += 1
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
            }
        }
    }

    /// Kérés küldése: hálózati hiba → .network, nem 200 → .http(kód, üzenet).
    static func send(_ request: URLRequest) async throws -> Data {
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw ClaudeError.network
        }
        let (data, response) = result
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?.error.message
                ?? String(data: data, encoding: .utf8) ?? ""
            throw ClaudeError.http(status, message)
        }
        return data
    }

    private func completeClaude(system: String, prompt: String, maxTokens: Int) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": prompt]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await Self.send(request)
        guard let decoded = try? JSONDecoder().decode(MessageResponse.self, from: data) else {
            throw ClaudeError.badResponse
        }
        let text = decoded.content.compactMap { $0.text }.joined()
        guard !text.isEmpty else { throw ClaudeError.badResponse }
        return text
    }

    /// Gemini generateContent API. A "gondolkodó" modellek a kimeneti keretből gondolkodnak,
    /// ezért a keret legalább 2048 token, különben a válasz csonka lehet.
    private func completeGemini(model: String, system: String, prompt: String, maxTokens: Int, json: Bool) async throws -> String {
        let escapedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(escapedModel):generateContent") else {
            throw ClaudeError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        var generationConfig: [String: Any] = [
            "maxOutputTokens": max(maxTokens, 2048),
            "temperature": 0.4
        ]
        if json { generationConfig["responseMimeType"] = "application/json" }

        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": generationConfig
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await Self.send(request)
        guard let decoded = try? JSONDecoder().decode(GeminiResponse.self, from: data) else {
            throw ClaudeError.badResponse
        }
        let text = (decoded.candidates?.first?.content?.parts ?? [])
            .filter { $0.thought != true }
            .compactMap { $0.text }
            .joined()
        guard !text.isEmpty else { throw ClaudeError.badResponse }
        return text
    }

    /// JSON-választ kér, és a szövegből kivágja az első {...} objektumot.
    func completeJSON<T: Decodable>(_ type: T.Type, system: String, prompt: String, maxTokens: Int = 600) async throws -> T {
        let text = try await complete(system: system + "\nCsak egyetlen JSON objektummal válaszolj, más szöveg nélkül.",
                                      prompt: prompt, maxTokens: maxTokens, json: true)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw ClaudeError.badResponse
        }
        let json = String(text[start...end])
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            throw ClaudeError.badResponse
        }
        return decoded
    }

    // MARK: Feladatok

    private static let tutorSystem = """
    Magyar anyanyelvű, választékos stílusú nyelvi tanár vagy. Egy felnőtt, anyanyelvi \
    beszélő fejleszti a szókincsét. Röviden, barátságosan, magyarul válaszolj, tegezve.
    """

    /// A "Mondd másképp" válasz értékelése.
    func evaluateRephrase(original: String, target: String, answer: String) async throws -> RephraseFeedback {
        let prompt = """
        Az eredeti mondat: „\(original)”
        A célszó: „\(target)”
        A felhasználó átírása: „\(answer)”

        Helyesen és természetesen használta-e a célszót (vagy annak egy ragozott alakját)? \
        Megmaradt-e az eredeti jelentés? Adj 1–2 mondatos visszajelzést, ha kell, egy jobb változattal.
        Javasolj értékelést: 1 = nem használta vagy rosszul, 2 = érthető, de döcögős, \
        3 = jó, 4 = kifejezetten elegáns.
        Formátum: {"feedback": "...", "rating": 3}
        """
        return try await completeJSON(RephraseFeedback.self, system: Self.tutorSystem, prompt: prompt, maxTokens: 300)
    }

    /// Egy új szó vagy fogalom mezőinek kitöltése.
    func fill(term: String, kind: ItemKind) async throws -> WordFill {
        let prompt: String
        if kind == .expression {
            prompt = """
            Magyar kifejezés vagy szókapcsolat, amit a felhasználó a hétköznapokban hallott: „\(term)”
            1. Tömör, 1 mondatos jelentés, amelyben a kifejezés NEM szerepel.
            2. Legfeljebb 3 hasonló jelentésű kifejezés vagy szó.
            3. Egy természetes példamondat a kifejezéssel.
            4. Egy második, hétköznapi mondat, amelyben a kifejezés szerepel, és a környezetből kitalálható.
            Ha a kifejezés elírt vagy ritka alakban szerepel, a szokásos alakjára vonatkozóan válaszolj.
            Formátum: {"definition": "...", "synonyms": ["..."], "example": "...", "plainSentence": "..."}
            """
        } else if kind == .concept {
            prompt = """
            Fogalom: „\(term)”
            Adj egy tömör, 1 mondatos magyar meghatározást, amelyben a fogalom neve NEM szerepel, \
            legfeljebb 3 rokon értelmű vagy kapcsolódó kifejezést, és egy példamondatot.
            Formátum: {"definition": "...", "synonyms": ["..."], "example": "...", "plainSentence": ""}
            """
        } else {
            prompt = """
            Szó: „\(term)”
            1. Tömör, 1 mondatos magyar meghatározás, amelyben a szó NEM szerepel.
            2. Legfeljebb 4 rokon értelmű szó, a leggyakoribbtól a ritkábbig.
            3. Egy példamondat, amely a szót természetesen használja.
            4. Egy második, hétköznapi mondat, amelyben a szó pontosan egyszer szerepel, \
            és a környezetből kitalálható, ha kitakarjuk.
            Formátum: {"definition": "...", "synonyms": ["..."], "example": "...", "plainSentence": "..."}
            """
        }
        return try await completeJSON(WordFill.self, system: Self.tutorSystem, prompt: prompt)
    }

    /// Mondat a "Hiányzó szó" feladathoz: a szó pontosan egyszer szerepel benne, és a környezetből kitalálható.
    func clozeSentence(for term: String, definition: String) async throws -> String {
        let prompt = """
        Írj egy természetes, hétköznapi magyar mondatot (10–20 szó), amelyben a „\(term)” szó \
        pontosan egyszer szerepel, lehetőleg alapalakban (ragozva is lehet). \
        A mondat környezete legyen olyan, hogy ha a szót kitakarjuk, a jelentés alapján ki lehessen találni. \
        A szó jelentése: \(definition.isEmpty ? "nincs megadva" : definition)
        Csak a mondatot írd le, idézőjel nélkül.
        """
        let text = try await complete(system: Self.tutorSystem, prompt: prompt, maxTokens: 200)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"„”"))
    }

    /// Képi asszociáció-ötletek egy névhez.
    func associationIdeas(name: String, trait: String) async throws -> String {
        let prompt = """
        Név: \(name). Jellemző: \(trait.isEmpty ? "nincs megadva" : trait).
        Adj 3 rövid, képszerű, kicsit vicces asszociációt, amivel könnyebb megjegyezni a nevet \
        (pl. Kovács → kalapács). Soronként egyet, számozás nélkül.
        """
        return try await complete(system: Self.tutorSystem, prompt: prompt, maxTokens: 200)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Szinonimagyűjtés ellenőrzése: illik-e az adott szó a célszó jelentéséhez.
    func judgeSynonyms(term: String, definition: String, words: [String]) async throws -> [SynonymJudgement] {
        let list = words.map { "- \($0)" }.joined(separator: "\n")
        let prompt = """
        Célszó: „\(term)”
        Jelentése ebben a gyakorlatban: \(definition.isEmpty ? "(a leggyakoribb jelentése)" : definition)

        A felhasználó ezeket írta rokon értelmű szóként:
        \(list)

        Mindegyikről döntsd el, hogy ebben a jelentésben helyettesítheti-e a célszót egy mondatban \
        (nagyjából azonos jelentés, hasonló szófaj). Ha csak a célszó egy MÁSIK jelentésében \
        rokon értelmű, az nem illik. Elírást nézd el, ha egyértelmű. A note legyen rövid (max. 8 szó), \
        és csak akkor töltsd ki, ha a szó nem illik.
        Formátum: {"results": [{"word": "...", "fits": true, "note": ""}]}
        """
        let response = try await completeJSON(SynonymJudgementList.self, system: Self.tutorSystem,
                                              prompt: prompt, maxTokens: 600)
        return response.results
    }

    /// Bemelegítő sprint ellenőrzése: megfelel-e a szó a feladatnak (kezdőbetű, szófaj, kategória).
    func judgeFluency(prompt task: String, words: [String]) async throws -> [SynonymJudgement] {
        let list = words.map { "- \($0)" }.joined(separator: "\n")
        let prompt = """
        Feladat egy magyar szókincs-gyakorlatban: „\(task)”

        A felhasználó ezeket a szavakat írta:
        \(list)

        Mindegyikről döntsd el, megfelel-e a feladatnak: létező magyar szó, a megadott betűvel kezdődik \
        (ha a feladat betűt kér; a kettős betű, pl. „sz”, önálló betű), a kért szófajú (ha a feladat \
        szófajt kér; a szótári alakot nézd), és a kért kategóriába vagy jelentéskörbe tartozik. \
        Egyértelmű elírást nézz el. A note legyen rövid (max. 6 szó), és csak akkor töltsd ki, ha nem felel meg \
        (pl. „főnév, nem melléknév”, „nem létező szó”).
        Formátum: {"results": [{"word": "...", "fits": true, "note": ""}]}
        """
        let response = try await completeJSON(SynonymJudgementList.self, system: Self.tutorSystem,
                                              prompt: prompt, maxTokens: 900)
        return response.results
    }

    /// A szinonimaszótárból választott szavak kiegészítése: meghatározás, szinonimák, példa- és kiinduló mondat.
    /// Közben kiszűri, amit nem érdemes gyakorolni (keep = false).
    func describeWords(_ terms: [String]) async throws -> [GeneratedWord] {
        let list = terms.map { "- \($0)" }.joined(separator: "\n")
        let prompt = """
        Egy felnőtt, anyanyelvi beszélő szókincsbővítő appjához választottam ki ezeket a szavakat \
        egy szinonimaszótárból:
        \(list)

        Mindegyikről döntsd el, érdemes-e gyakorolni ("keep"). Akkor érdemes, ha választékos vagy \
        ritkábban előhívott, de mai, élő szó (középhaladó–haladó szint). NE érdemes (keep: false), ha \
        túl köznapi alapszó (pl. ház, megy, szép), elavult vagy archaikus, tájszó, szakszó, durva, \
        idegen rövidítés, vagy nem önálló szótári szó.
        Ha keep: true, add meg:
        - "definition": tömör, 1 mondatos meghatározás, amelyben a szó NEM szerepel
        - "synonyms": 3–4 rokon értelmű szó, a gyakoribbtól a ritkábbig
        - "example": természetes példamondat a szóval
        - "plainSentence": egy második, hétköznapi mondat, amelyben a szó pontosan egyszer szerepel, \
        és a környezetből kitalálható, ha kitakarjuk
        Ha keep: false, a többi mezőt hagyd üresen.
        Formátum: {"words": [{"term": "...", "keep": true, "definition": "...", "synonyms": ["..."], "example": "...", "plainSentence": "..."}]}
        """
        let response = try await completeJSON(GeneratedWordList.self, system: Self.tutorSystem,
                                              prompt: prompt, maxTokens: 6000)
        return response.words
    }

    /// Kapcsolat tesztelése a Beállításokból.
    func ping() async throws -> String {
        try await complete(system: "Válaszolj egy szóval.", prompt: "Mondd azt, hogy: rendben", maxTokens: 10)
    }
}

// MARK: - API típusok

private struct MessageResponse: Decodable {
    struct Block: Decodable {
        let type: String
        let text: String?
    }
    let content: [Block]
}

private struct GeminiResponse: Decodable {
    struct Candidate: Decodable { let content: Content? }
    struct Content: Decodable { let parts: [Part]? }
    struct Part: Decodable {
        let text: String?
        let thought: Bool?
    }
    let candidates: [Candidate]?
}

/// Claude és Gemini hibaüzenete is {"error": {"message": ...}} alakú.
private struct APIErrorEnvelope: Decodable {
    struct Detail: Decodable { let message: String }
    let error: Detail
}

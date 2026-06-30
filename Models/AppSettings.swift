import Foundation

enum LiveStatusLevel: String, Codable {
    case stopped
    case connecting
    case running
    case error
}

struct DisplayLine: Identifiable, Equatable {
    let id: UUID
    let translatedText: String
    let originalText: String?
    let languageCode: String?
    let timestamp: Date

    init(translatedText: String, originalText: String? = nil, languageCode: String? = nil, timestamp: Date = Date()) {
        self.id = UUID()
        self.translatedText = translatedText
        self.originalText = originalText
        self.languageCode = languageCode
        self.timestamp = timestamp
    }
}

struct AppSettings: Codable, Equatable {
    var apiKey: String = ""
    var languageA: String = {
        let code = Locale.current.language.languageCode?.identifier ?? "zh"
        return TranslationLanguage.all.contains(where: { $0.id == code }) ? code : "zh"
    }()
    var languageB: String = "en"
    var targetLanguageCode: String = "en"
    var userPrompt: String = "Translate the incoming speech naturally. Keep names, code terms, and product names intact."
    var echoTargetLanguage: Bool = false
    var audioPlayerVolume: Double = 1.0
    var audioPlayerMuted: Bool = false

    func requiresSessionRestart(comparedTo other: AppSettings) -> Bool {
        apiKey != other.apiKey
            || languageA != other.languageA
            || languageB != other.languageB
            || userPrompt != other.userPrompt
            || echoTargetLanguage != other.echoTargetLanguage
    }

    func settingsForSessionA() -> AppSettings {
        var copy = self
        copy.targetLanguageCode = languageB
        return copy
    }

    func settingsForSessionB() -> AppSettings {
        var copy = self
        copy.targetLanguageCode = languageA
        return copy
    }
}

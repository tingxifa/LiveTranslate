import Foundation
import Combine
import SwiftUI
import AVFoundation

@MainActor
final class ConversationViewModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            saveSettings()
            rebuildRunningSessionIfNeeded(oldValue: oldValue)
            updateAudioPlayerVolume()
        }
    }

    @Published private(set) var personALines: [DisplayLine] = []
    @Published private(set) var personBLines: [DisplayLine] = []
    @Published private(set) var personADraft = ""
    @Published private(set) var personBDraft = ""
    @Published private(set) var isRunning = false
    @Published private(set) var statusMessage = "Ready"
    @Published private(set) var statusLevel: LiveStatusLevel = .stopped
    @Published private(set) var transcriptSessions: [TranscriptSession] = []
    @Published private(set) var audioLevel: Float = 0.0
    @Published var showSettings = false

    var isProviderConfigured: Bool {
        !settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private let settingsURL: URL
    private let transcriptsURL: URL

    private var sessionA: GeminiLiveTranslateClient?
    private var sessionB: GeminiLiveTranslateClient?
    private var microphoneCapture: MicrophoneCapture?
    private let audioPlayer = PCM16AudioPlayer()
    private var restartTask: Task<Void, Never>?
    private var currentSessionID: UUID?
    private var chunkCount = 0
    private var lastAudioStatusAt = Date.distantPast

    // Minimal feedback suppression — only prevent speaker→mic loop
    nonisolated(unsafe) private var lastAudioPlaybackTime: Date = .distantPast
    private let playbackCooldown: TimeInterval = 0.5

    // Session A buffers (Person A speaks langA → translated to langB → shown to Person B)
    private var sessionA_originalDraft = ""
    private var sessionA_captionDraft = ""
    private var sessionA_completedOriginals: [String] = []

    // Session B buffers (Person B speaks langB → translated to langA → shown to Person A)
    private var sessionB_originalDraft = ""
    private var sessionB_captionDraft = ""
    private var sessionB_completedOriginals: [String] = []

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LiveTranslate", isDirectory: true)
        settingsURL = docs.appendingPathComponent("settings.json")
        transcriptsURL = docs.appendingPathComponent("transcripts.json")
        if let data = try? Data(contentsOf: settingsURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        loadTranscriptSessions()
        updateAudioPlayerVolume()
    }

    // MARK: - Lifecycle

    func start() async {
        guard isProviderConfigured else {
            statusMessage = "Add API key in Settings"
            statusLevel = .error
            showSettings = true
            return
        }
        guard !isRunning else { return }

        clearSessionState()
        beginTranscriptSession()
        statusMessage = "Connecting"
        statusLevel = .connecting
        configureAudioSession()

        // Session A: target = langB (translates A's speech for B)
        var sA = settings
        sA.targetLanguageCode = settings.languageB
        sA.echoTargetLanguage = false

        // Session B: target = langA (translates B's speech for A)
        var sB = settings
        sB.targetLanguageCode = settings.languageA
        sB.echoTargetLanguage = false

        let clientA = GeminiLiveTranslateClient(settings: sA)
        let clientB = GeminiLiveTranslateClient(settings: sB)

        // --- Session A callbacks (exactly like macOS) ---
        clientA.onInputTranscript = { [weak self] text, _ in
            Task { @MainActor in self?.appendOriginal(text, session: .a) }
        }
        clientA.onOutputTranscript = { [weak self] text, lang in
            Task { @MainActor in self?.appendCaption(text, language: lang, session: .a) }
        }
        clientA.onAudioChunk = { [weak self] data in
            guard let self else { return }
            self.lastAudioPlaybackTime = Date()
            self.audioPlayer.playPCM16(data, sampleRate: 24_000)
        }
        clientA.onStatus = { [weak self] msg in
            Task { @MainActor in self?.handleClientStatus(msg) }
        }

        // --- Session B callbacks (exactly like macOS) ---
        clientB.onInputTranscript = { [weak self] text, _ in
            Task { @MainActor in self?.appendOriginal(text, session: .b) }
        }
        clientB.onOutputTranscript = { [weak self] text, lang in
            Task { @MainActor in self?.appendCaption(text, language: lang, session: .b) }
        }
        clientB.onAudioChunk = { [weak self] data in
            guard let self else { return }
            self.lastAudioPlaybackTime = Date()
            self.audioPlayer.playPCM16(data, sampleRate: 24_000)
        }
        clientB.onStatus = { [weak self] msg in
            Task { @MainActor in self?.handleClientStatus(msg) }
        }

        do {
            async let cA: () = clientA.connect()
            async let cB: () = clientB.connect()
            try await cA
            try await cB
            self.sessionA = clientA
            self.sessionB = clientB

            let mic = MicrophoneCapture(onAudioChunk: { [weak self] data in
                guard let self else { return }
                // Skip sending while translated audio is playing back
                guard Date().timeIntervalSince(self.lastAudioPlaybackTime) >= self.playbackCooldown else { return }

                let level = Self.calculateRMS(data: data)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.audioLevel = self.audioLevel * 0.7 + level * 0.3
                    self.chunkCount += 1
                    let now = Date()
                    if now.timeIntervalSince(self.lastAudioStatusAt) >= 1 {
                        self.lastAudioStatusAt = now
                        self.statusMessage = "Listening · \(self.chunkCount) chunks"
                        self.statusLevel = .running
                    }
                }
                // Feed same audio to both sessions
                Task { await self.sessionA?.sendAudio(data) }
                Task { await self.sessionB?.sendAudio(data) }
            })
            try await mic.start()
            microphoneCapture = mic

            isRunning = true
            statusMessage = "Listening"
            statusLevel = .running
            enableKeepScreenOn()
        } catch {
            await stop()
            statusMessage = error.localizedDescription
            statusLevel = .error
        }
    }

    func stop() async {
        restartTask?.cancel()
        restartTask = nil
        microphoneCapture?.stop()
        microphoneCapture = nil
        sessionA?.close()
        sessionA = nil
        sessionB?.close()
        sessionB = nil
        audioPlayer.stop()
        finishTranscriptSession()
        audioLevel = 0.0
        isRunning = false
        statusMessage = "Stopped"
        statusLevel = .stopped
        disableKeepScreenOn()
    }

    func toggle() {
        Task { isRunning ? await stop() : await start() }
    }

    func swapLanguages() {
        let temp = settings.languageA
        settings.languageA = settings.languageB
        settings.languageB = temp
    }

    // MARK: - Text Processing (mirrors macOS AppState exactly)

    private enum Session { case a, b }

    private func appendOriginal(_ text: String, session: Session) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch session {
        case .a:
            let pending = sessionA_originalDraft + (sessionA_originalDraft.isEmpty ? "" : " ") + trimmed
            let r = completedSentences(from: pending)
            sessionA_completedOriginals.append(contentsOf: r.completed)
            sessionA_originalDraft = r.remainder
        case .b:
            let pending = sessionB_originalDraft + (sessionB_originalDraft.isEmpty ? "" : " ") + trimmed
            let r = completedSentences(from: pending)
            sessionB_completedOriginals.append(contentsOf: r.completed)
            sessionB_originalDraft = r.remainder
        }
    }

    private func appendCaption(_ text: String, language: String?, session: Session) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        switch session {
        case .a:
            let pending = sessionA_captionDraft + (sessionA_captionDraft.isEmpty ? "" : " ") + trimmed
            let r = completedSentences(from: pending)
            for sentence in r.completed {
                let original: String?
                if !sessionA_completedOriginals.isEmpty {
                    original = sessionA_completedOriginals.removeFirst()
                } else if !sessionA_originalDraft.isEmpty {
                    original = sessionA_originalDraft; sessionA_originalDraft = ""
                } else {
                    original = nil
                }
                personBLines.append(DisplayLine(translatedText: sentence, originalText: original, languageCode: language))
            }
            sessionA_captionDraft = r.remainder
            personBDraft = sessionA_captionDraft
            if personBLines.count > 80 { personBLines.removeFirst(personBLines.count - 80) }

        case .b:
            let pending = sessionB_captionDraft + (sessionB_captionDraft.isEmpty ? "" : " ") + trimmed
            let r = completedSentences(from: pending)
            for sentence in r.completed {
                let original: String?
                if !sessionB_completedOriginals.isEmpty {
                    original = sessionB_completedOriginals.removeFirst()
                } else if !sessionB_originalDraft.isEmpty {
                    original = sessionB_originalDraft; sessionB_originalDraft = ""
                } else {
                    original = nil
                }
                personALines.append(DisplayLine(translatedText: sentence, originalText: original, languageCode: language))
            }
            sessionB_captionDraft = r.remainder
            personADraft = sessionB_captionDraft
            if personALines.count > 80 { personALines.removeFirst(personALines.count - 80) }
        }
    }

    // MARK: - Sentence Splitting (identical to macOS)

    private func completedSentences(from text: String) -> (completed: [String], remainder: String) {
        let terminators = CharacterSet(charactersIn: ".?!。？！")
        var completed: [String] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let scalar = text[index].unicodeScalars.first
            if let scalar, terminators.contains(scalar) {
                var end = text.index(after: index)
                while end < text.endIndex,
                      let ns = text[end].unicodeScalars.first,
                      terminators.contains(ns) { end = text.index(after: end) }
                var isEnd = false
                if end == text.endIndex { isEnd = true }
                else if let ns = text[end].unicodeScalars.first,
                        CharacterSet.whitespacesAndNewlines.contains(ns) { isEnd = true }
                if isEnd {
                    let s = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty { completed.append(s) }
                    start = end
                }
                index = end
            } else {
                index = text.index(after: index)
            }
        }
        let remainder = String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (completed, remainder)
    }

    // MARK: - Audio

    nonisolated private static func calculateRMS(data: Data) -> Float {
        let count = data.count / 2
        guard count > 0 else { return 0 }
        return data.withUnsafeBytes { buffer -> Float in
            guard let pointer = buffer.bindMemory(to: Int16.self).baseAddress else { return 0 }
            var sum: Float = 0
            for i in 0..<count { let s = Float(pointer[i]); sum += s * s }
            return min(sqrt(sum / Float(count)) / 32767.0, 1.0)
        }
    }

    private func configureAudioSession() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try s.setActive(true)
        } catch {
            statusMessage = "Audio session error: \(error.localizedDescription)"
            statusLevel = .error
        }
    }

    private func updateAudioPlayerVolume() {
        audioPlayer.setVolume(Float(settings.audioPlayerMuted ? 0.0 : settings.audioPlayerVolume))
    }

    private func enableKeepScreenOn() { UIApplication.shared.isIdleTimerDisabled = true }
    private func disableKeepScreenOn() { UIApplication.shared.isIdleTimerDisabled = false }

    private func handleClientStatus(_ message: String) {
        let l = message.lowercased()
        if l.contains("error") || l.contains("failed") || l.contains("closed") || l.contains("disconnected") {
            statusMessage = message; statusLevel = .error
        } else if l.contains("ready") || l.contains("listening") || l.contains("receiving") {
            statusMessage = message; statusLevel = .running
        }
    }

    // MARK: - Settings

    func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { [weak self] v in DispatchQueue.main.async { self?.settings[keyPath: keyPath] = v } }
        )
    }

    private func saveSettings() {
        do {
            try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(settings).write(to: settingsURL, options: [.atomic])
        } catch { statusMessage = "Cannot save settings"; statusLevel = .error }
    }

    private func rebuildRunningSessionIfNeeded(oldValue: AppSettings) {
        guard isRunning, settings.requiresSessionRestart(comparedTo: oldValue) else { return }
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            await self?.stop(); await self?.start()
        }
    }

    // MARK: - Transcripts

    private func clearSessionState() {
        personALines.removeAll(); personBLines.removeAll()
        personADraft = ""; personBDraft = ""
        sessionA_originalDraft = ""; sessionA_captionDraft = ""; sessionA_completedOriginals.removeAll()
        sessionB_originalDraft = ""; sessionB_captionDraft = ""; sessionB_completedOriginals.removeAll()
        chunkCount = 0; lastAudioStatusAt = .distantPast; audioLevel = 0.0
    }

    private func beginTranscriptSession() {
        let a = TranslationLanguage.name(for: settings.languageA)
        let b = TranslationLanguage.name(for: settings.languageB)
        let s = TranscriptSession(id: UUID(), startedAt: Date(), endedAt: nil,
                                  targetLanguage: "\(a) ↔ \(b)", audioSource: "Microphone", lines: [])
        currentSessionID = s.id
        transcriptSessions.insert(s, at: 0)
    }

    private func finishTranscriptSession() {
        guard let sid = currentSessionID,
              let idx = transcriptSessions.firstIndex(where: { $0.id == sid }) else { return }
        // Flush remaining drafts
        if !sessionA_captionDraft.isEmpty {
            let orig = !sessionA_completedOriginals.isEmpty
                ? sessionA_completedOriginals.joined(separator: " ")
                : (sessionA_originalDraft.isEmpty ? nil : sessionA_originalDraft)
            personBLines.append(DisplayLine(translatedText: sessionA_captionDraft, originalText: orig, languageCode: settings.languageB))
        }
        if !sessionB_captionDraft.isEmpty {
            let orig = !sessionB_completedOriginals.isEmpty
                ? sessionB_completedOriginals.joined(separator: " ")
                : (sessionB_originalDraft.isEmpty ? nil : sessionB_originalDraft)
            personALines.append(DisplayLine(translatedText: sessionB_captionDraft, originalText: orig, languageCode: settings.languageA))
        }
        var all = (personALines + personBLines).map {
            TranscriptLine(text: $0.translatedText, originalText: $0.originalText, languageCode: $0.languageCode, timestamp: $0.timestamp)
        }
        all.sort { $0.timestamp < $1.timestamp }
        var session = transcriptSessions[idx]
        session.lines = all; session.endedAt = Date()
        transcriptSessions[idx] = session; currentSessionID = nil
        saveTranscriptSessions()
    }

    func deleteTranscriptSession(_ s: TranscriptSession) {
        transcriptSessions.removeAll { $0.id == s.id }; saveTranscriptSessions()
    }
    func deleteAllTranscriptSessions() {
        transcriptSessions.removeAll(); saveTranscriptSessions()
    }

    private func saveTranscriptSessions() {
        do {
            try FileManager.default.createDirectory(at: transcriptsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(transcriptSessions).write(to: transcriptsURL, options: [.atomic])
        } catch { statusMessage = "Cannot save transcripts"; statusLevel = .error }
    }

    private func loadTranscriptSessions() {
        guard let data = try? Data(contentsOf: transcriptsURL),
              let d = try? JSONDecoder().decode([TranscriptSession].self, from: data) else { return }
        transcriptSessions = d
    }

    // MARK: - API Key Verification

    func verifyGeminiToken() async throws {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw NSError(domain: "LiveTranslate", code: 400, userInfo: [NSLocalizedDescriptionKey: "API Key cannot be empty"])
        }
        for model in ["gemini-3.1-flash-lite", "gemini-2.5-flash", "gemini-1.5-flash"] {
            do { try await pingGeminiModel(model, withKey: key); return } catch {
                let e = error as NSError
                if e.domain == "LiveTranslate" && (e.code == 400 || e.code == 403),
                   e.localizedDescription.contains("API key not valid") || e.localizedDescription.contains("API_KEY_INVALID") {
                    throw error
                }
            }
        }
        throw NSError(domain: "LiveTranslate", code: 500, userInfo: [NSLocalizedDescriptionKey: "Verification failed"])
    }

    private func pingGeminiModel(_ name: String, withKey key: String) async throws {
        guard let ek = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent?key=\(ek)") else {
            throw NSError(domain: "LiveTranslate", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid API key format"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["contents": [["parts": [["text": "ping"]]]]])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "LiveTranslate", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        if http.statusCode != 200 {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let e = obj["error"] as? [String: Any], let m = e["message"] as? String {
                throw NSError(domain: "LiveTranslate", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: m])
            }
            throw NSError(domain: "LiveTranslate", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
    }
}

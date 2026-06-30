import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var viewModel: ConversationViewModel
    @Environment(\.dismiss) var dismiss
    @State private var verifyState: VerifyState = .idle

    private enum VerifyState: Equatable {
        case idle, verifying, success, failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Languages") {
                    Picker("Person A speaks", selection: viewModel.binding(\.languageA)) {
                        ForEach(TranslationLanguage.all) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }

                    Picker("Person B speaks", selection: viewModel.binding(\.languageB)) {
                        ForEach(TranslationLanguage.all) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }

                    Button("Swap Languages") {
                        viewModel.swapLanguages()
                    }
                }

                Section("API Key") {
                    SecureField("Gemini API Key", text: viewModel.binding(\.apiKey))
                        .textContentType(.password)
                        .autocorrectionDisabled()

                    HStack {
                        Button("Verify") {
                            verifyKey()
                        }
                        .disabled(viewModel.settings.apiKey.isEmpty)

                        Spacer()

                        switch verifyState {
                        case .idle:
                            EmptyView()
                        case .verifying:
                            ProgressView()
                        case .success:
                            Label("Valid", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        case .failed(let msg):
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                Section("Translation") {
                    TextField("Custom prompt", text: viewModel.binding(\.userPrompt), axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("Audio") {
                    HStack {
                        Image(systemName: viewModel.settings.audioPlayerMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(.secondary)
                            .onTapGesture {
                                viewModel.settings.audioPlayerMuted.toggle()
                            }
                        Slider(value: viewModel.binding(\.audioPlayerVolume), in: 0...1)
                    }
                }

                Section {
                    NavigationLink("Conversation History") {
                        TranscriptsHistoryView()
                            .environmentObject(viewModel)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func verifyKey() {
        verifyState = .verifying
        Task {
            do {
                try await viewModel.verifyGeminiToken()
                verifyState = .success
            } catch {
                verifyState = .failed(error.localizedDescription)
            }
        }
    }
}

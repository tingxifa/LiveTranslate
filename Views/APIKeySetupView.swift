import SwiftUI

struct APIKeySetupView: View {
    @EnvironmentObject var viewModel: ConversationViewModel
    @State private var apiKey = ""
    @State private var verifyState: VerifyState = .idle

    private enum VerifyState: Equatable {
        case idle, verifying, success, failed(String)
    }

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(.blue)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 8) {
                Text("LiveTranslate")
                    .font(.largeTitle.bold())
                Text("Real-time face-to-face voice translation")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Gemini API Key")
                        .font(.headline)

                    SecureField("Enter your API key", text: $apiKey)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                }

                HStack {
                    Picker("Your language", selection: viewModel.binding(\.languageA)) {
                        ForEach(TranslationLanguage.all) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }
                    .pickerStyle(.menu)

                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(.secondary)

                    Picker("Their language", selection: viewModel.binding(\.languageB)) {
                        ForEach(TranslationLanguage.all) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .padding(.horizontal, 32)

            Button {
                getStarted()
            } label: {
                Group {
                    switch verifyState {
                    case .verifying:
                        ProgressView()
                            .tint(.white)
                    default:
                        Text("Get Started")
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(.blue)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(apiKey.isEmpty || verifyState == .verifying)
            .padding(.horizontal, 32)

            if case .failed(let msg) = verifyState {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
    }

    private func getStarted() {
        verifyState = .verifying
        viewModel.settings.apiKey = apiKey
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

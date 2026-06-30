import SwiftUI

struct ConversationView: View {
    @EnvironmentObject var viewModel: ConversationViewModel

    var body: some View {
        GeometryReader { geo in
            let controlHeight: CGFloat = 50
            let halfHeight = (geo.size.height - controlHeight) / 2

            VStack(spacing: 0) {
                // Person A's half (rotated 180° for person sitting opposite)
                PersonHalfView(
                    languageLabel: TranslationLanguage.name(for: viewModel.settings.languageA),
                    lines: viewModel.personALines,
                    draft: viewModel.personADraft,
                    statusLevel: viewModel.statusLevel,
                    audioLevel: viewModel.audioLevel
                )
                .frame(height: halfHeight)
                .rotationEffect(.degrees(180))

                CenterDividerView(viewModel: viewModel)
                    .frame(height: controlHeight)

                // Person B's half (normal orientation)
                PersonHalfView(
                    languageLabel: TranslationLanguage.name(for: viewModel.settings.languageB),
                    lines: viewModel.personBLines,
                    draft: viewModel.personBDraft,
                    statusLevel: viewModel.statusLevel,
                    audioLevel: viewModel.audioLevel
                )
                .frame(height: halfHeight)
            }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $viewModel.showSettings) {
            SettingsView()
                .environmentObject(viewModel)
        }
    }
}

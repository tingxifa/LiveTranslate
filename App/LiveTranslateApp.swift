import SwiftUI

@main
struct LiveTranslateApp: App {
    @StateObject private var viewModel = ConversationViewModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if viewModel.isProviderConfigured {
                    ConversationView()
                } else {
                    APIKeySetupView()
                }
            }
            .environmentObject(viewModel)
        }
    }
}

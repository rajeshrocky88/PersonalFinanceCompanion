import SwiftUI

@main
struct PersonalFinanceCompanionApp: App {
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if appViewModel.isAuthenticatedAndSynced {
                    HomeView(viewModel: appViewModel)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    LoginView(viewModel: appViewModel)
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.28), value: appViewModel.isAuthenticatedAndSynced)
            .onOpenURL { url in
                _ = appViewModel.handleOpenURL(url)
            }
            .task {
                await appViewModel.restoreSessionIfAvailable()
            }
        }
    }
}

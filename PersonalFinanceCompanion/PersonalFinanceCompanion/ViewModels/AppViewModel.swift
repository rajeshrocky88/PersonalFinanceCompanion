import Foundation
import Observation

struct AlertItem: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
}

struct ToastBanner: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let isSuccess: Bool
}

@MainActor
@Observable
final class AppViewModel {
    private let authService: GoogleAuthProviding
    private let driveService: GoogleDriveServicing

    var currentUser: AuthenticatedGoogleUser?
    var folderId: String?
    var catalog: MobileCatalog?
    var pendingInboxCount: Int = 0
    var isDemoMode: Bool = false
    var demoTransactions: [MobileTransaction] = []

    var isRestoringSession: Bool = false
    var isBusy: Bool = false
    var loadingStepText: String?
    var isShowingAddTransaction: Bool = false
    var isShowingReceiptScanner: Bool = false
    var isShowingVoiceEntry: Bool = false
    var pendingFormDraft: NaturalLanguageTransactionDraft?

    var activeAlert: AlertItem?
    var toastBanner: ToastBanner?

    private var toastDismissTask: Task<Void, Never>?

    convenience init() {
        self.init(
            authService: GoogleAuthService(),
            driveService: GoogleDriveService()
        )
    }

    init(
        authService: GoogleAuthProviding,
        driveService: GoogleDriveServicing
    ) {
        self.authService = authService
        self.driveService = driveService
    }

    var isAuthenticatedAndSynced: Bool {
        currentUser != nil && catalog != nil
    }

    var hasIncompleteSyncAfterAuth: Bool {
        currentUser != nil && catalog == nil && !isBusy && !isRestoringSession
    }

    var demoInboxJSONPreview: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(MobileTransactionsInbox(transactions: demoTransactions)),
              let jsonString = String(data: data, encoding: .utf8) else {
            return "{ \"transactions\": [] }"
        }
        return jsonString
    }

    func restoreSessionIfAvailable() async {
        isRestoringSession = true
        defer { isRestoringSession = false }

        do {
            guard let restoredUser = try await authService.restorePreviousSession() else {
                return
            }
            currentUser = restoredUser
            await loadCatalogFromDrive()
        } catch GoogleAuthError.missingClientID {
            // Leave on LoginView until user configures Info.plist or taps Sign In.
        } catch {
            presentError(title: "Session Restore Failed", error: error)
        }
    }

    func signIn() async {
        guard !isBusy else { return }
        isBusy = true
        loadingStepText = "Signing in with Google..."

        defer {
            isBusy = false
            loadingStepText = nil
        }

        do {
            let user = try await authService.signIn()
            currentUser = user
            await performDriveCatalogSync()
        } catch GoogleAuthError.cancelled {
            // User dismissed Google OAuth sheet; no alert needed.
        } catch {
            presentError(title: "Sign-In Failed", error: error)
        }
    }

    func startDemoMode() {
        isDemoMode = true
        currentUser = AuthenticatedGoogleUser(
            userID: "demo-user",
            email: "demo@personalfinance.app",
            givenName: "Alex",
            fullName: "Alex Morgan"
        )
        folderId = "demo-personal-finance-folder"
        catalog = .sample
        demoTransactions = []
        pendingInboxCount = 0
        activeAlert = nil
        showToast(
            ToastBanner(
                title: "Demo Mode Active",
                subtitle: "Loaded sample mobile_catalog.json",
                isSuccess: true
            )
        )
    }

    func refreshCatalog() async {
        guard currentUser != nil, !isBusy else { return }

        if isDemoMode {
            let sample = MobileCatalog.sample
            catalog = MobileCatalog(
                schemaVersion: sample.schemaVersion,
                updatedAt: ISO8601DateFormatter().string(from: Date()),
                currency: sample.currency,
                accounts: sample.accounts,
                categories: sample.categories
            )
            showToast(
                ToastBanner(
                    title: "Demo Catalog Refreshed",
                    subtitle: "\(sample.accounts.count) accounts • \(sample.categories.count) categories",
                    isSuccess: true
                )
            )
            return
        }

        await loadCatalogFromDrive()
    }

    func openAddTransaction(with draft: NaturalLanguageTransactionDraft? = nil) {
        pendingFormDraft = draft
        isShowingAddTransaction = true
    }

    func saveTransaction(_ transaction: MobileTransaction) async throws {
        try await saveTransactions([transaction])
    }

    func saveTransactions(_ transactions: [MobileTransaction]) async throws {
        guard !transactions.isEmpty else { return }

        if isDemoMode {
            demoTransactions.append(contentsOf: transactions)
            pendingInboxCount = demoTransactions.count

            let symbol = catalog?.currencySymbol ?? "$"
            let totalAmount = transactions.reduce(0.0) { $0 + $1.amount }
            let formattedAmount = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), totalAmount)
            let subtitle: String = transactions.count == 1
                ? "\(transactions[0].merchant) • \(symbol)\(formattedAmount)"
                : "\(transactions.count) transactions • \(symbol)\(formattedAmount)"
            showToast(
                ToastBanner(
                    title: "Saved to Demo Inbox",
                    subtitle: subtitle,
                    isSuccess: true
                )
            )
            return
        }

        let accessToken = try await authService.validAccessToken()

        let targetFolderId: String
        if let existingFolderId = folderId {
            targetFolderId = existingFolderId
        } else {
            let resolvedFolderId = try await driveService.locatePersonalFinanceFolderId(accessToken: accessToken)
            folderId = resolvedFolderId
            targetFolderId = resolvedFolderId
        }

        let updatedInbox = try await driveService.appendTransactions(
            transactions,
            folderId: targetFolderId,
            accessToken: accessToken
        )
        pendingInboxCount = updatedInbox.transactions.count

        let symbol = catalog?.currencySymbol ?? "$"
        let totalAmount = transactions.reduce(0.0) { $0 + $1.amount }
        let formattedAmount = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), totalAmount)
        let subtitle: String = transactions.count == 1
            ? "\(transactions[0].merchant) • \(symbol)\(formattedAmount)"
            : "\(transactions.count) transactions • \(symbol)\(formattedAmount)"
        showToast(
            ToastBanner(
                title: transactions.count == 1 ? "Transaction Saved to Drive" : "Transactions Saved to Drive",
                subtitle: subtitle,
                isSuccess: true
            )
        )
    }

    func signOut() {
        if !isDemoMode {
            authService.signOut()
        }
        isDemoMode = false
        demoTransactions = []
        currentUser = nil
        folderId = nil
        catalog = nil
        pendingInboxCount = 0
        isShowingAddTransaction = false
        isShowingReceiptScanner = false
        isShowingVoiceEntry = false
        pendingFormDraft = nil
        toastBanner = nil
        activeAlert = nil
    }

    func handleOpenURL(_ url: URL) -> Bool {
        authService.handleOpenURL(url)
    }

    func showToast(_ banner: ToastBanner) {
        toastDismissTask?.cancel()
        toastBanner = banner
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.toastBanner = nil
        }
    }

    // MARK: - Private Sync Helpers

    private func loadCatalogFromDrive() async {
        isBusy = true
        defer {
            isBusy = false
            loadingStepText = nil
        }

        await performDriveCatalogSync()
    }

    private func performDriveCatalogSync() async {
        do {
            loadingStepText = "Authorizing Google Drive..."
            let accessToken = try await authService.validAccessToken()

            loadingStepText = "Locating PersonalFinanceApp folder..."
            let resolvedFolderId = try await driveService.locatePersonalFinanceFolderId(accessToken: accessToken)
            folderId = resolvedFolderId

            loadingStepText = "Downloading mobile_catalog.json..."
            let fetchedCatalog = try await driveService.fetchMobileCatalog(
                folderId: resolvedFolderId,
                accessToken: accessToken
            )
            catalog = fetchedCatalog

            loadingStepText = "Checking mobile_transactions.json..."
            pendingInboxCount = (try? await driveService.fetchPendingTransactionsCount(
                folderId: resolvedFolderId,
                accessToken: accessToken
            )) ?? 0
        } catch {
            presentError(title: "Drive Sync Error", error: error)
        }
    }

    private func presentError(title: String, error: Error) {
        activeAlert = AlertItem(
            title: title,
            message: error.localizedDescription
        )
    }
}

// MARK: - SwiftUI Preview Helper

extension AppViewModel {
    static var previewAuthenticated: AppViewModel {
        let vm = AppViewModel(
            authService: MockGoogleAuthService(),
            driveService: MockGoogleDriveService()
        )
        vm.currentUser = AuthenticatedGoogleUser(
            userID: "preview-user",
            email: "alex@example.com",
            givenName: "Alex",
            fullName: "Alex Morgan"
        )
        vm.folderId = "preview-folder-id"
        vm.catalog = .sample
        vm.pendingInboxCount = 2
        vm.isRestoringSession = false
        return vm
    }
}

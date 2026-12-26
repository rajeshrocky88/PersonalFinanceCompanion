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
    private let storage: ProfileStoring

    var currentUser: AuthenticatedGoogleUser?
    var folderId: String?

    var profiles: [FinanceProfile]
    var activeProfile: FinanceProfile
    var catalogsByProfileId: [String: MobileCatalog]
    var remoteInboxCountsByProfileId: [String: Int] = [:]
    var offlineQueuesByProfileId: [String: [MobileTransaction]]
    var demoTransactionsByProfileId: [String: [MobileTransaction]] = [:]

    var isDemoMode: Bool = false
    var isRestoringSession: Bool = false
    var isBusy: Bool = false
    var loadingStepText: String?

    var isShowingAddTransaction: Bool = false
    var isShowingReceiptScanner: Bool = false
    var isShowingVoiceEntry: Bool = false
    var isShowingProfileSwitcher: Bool = false
    var pendingFormDraft: NaturalLanguageTransactionDraft?

    var activeAlert: AlertItem?
    var toastBanner: ToastBanner?

    private var toastDismissTask: Task<Void, Never>?

    convenience init() {
        self.init(
            authService: GoogleAuthService(),
            driveService: GoogleDriveService(),
            storage: ProfileStorageService()
        )
    }

    init(
        authService: GoogleAuthProviding,
        driveService: GoogleDriveServicing,
        storage: ProfileStoring = ProfileStorageService()
    ) {
        self.authService = authService
        self.driveService = driveService
        self.storage = storage

        let cachedProfiles = storage.loadCachedProfiles()
        let savedId = storage.loadActiveProfileId()
        self.profiles = cachedProfiles
        self.activeProfile = cachedProfiles.first(where: { $0.id == savedId })
            ?? cachedProfiles.first
            ?? .defaultPrimary
        self.catalogsByProfileId = storage.loadCachedCatalogs()
        self.offlineQueuesByProfileId = storage.loadOfflineQueues()
    }

    var catalog: MobileCatalog? {
        catalogsByProfileId[activeProfile.id]
    }

    var activeOfflineQueue: [MobileTransaction] {
        offlineQueuesByProfileId[activeProfile.id] ?? []
    }

    var totalOfflineQueuedCount: Int {
        offlineQueuesByProfileId.values.reduce(0) { $0 + $1.count }
    }

    var activeDemoTransactions: [MobileTransaction] {
        demoTransactionsByProfileId[activeProfile.id] ?? []
    }

    var pendingInboxCount: Int {
        if isDemoMode {
            return activeDemoTransactions.count
        }
        return (remoteInboxCountsByProfileId[activeProfile.id] ?? 0) + activeOfflineQueue.count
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
        let inbox = MobileTransactionsInbox(transactions: activeDemoTransactions)
        guard let data = try? encoder.encode(inbox),
              let jsonString = String(data: data, encoding: .utf8) else {
            return "{ \"transactions\": [] }"
        }
        return jsonString
    }

    // MARK: - Auth & Session Lifecycle

    func restoreSessionIfAvailable() async {
        isRestoringSession = true
        defer { isRestoringSession = false }

        do {
            guard let restoredUser = try await authService.restorePreviousSession() else {
                return
            }
            currentUser = restoredUser
            await loadProfilesAndCatalogFromDrive()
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
            await performDriveSync()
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
        profiles = [.sampleUS, .sampleIndia]
        activeProfile = .sampleUS
        catalogsByProfileId = [
            FinanceProfile.sampleUS.id: .sample,
            FinanceProfile.sampleIndia.id: .sampleIndia
        ]
        demoTransactionsByProfileId = [:]
        activeAlert = nil
        showToast(
            ToastBanner(
                title: "Demo Mode Active",
                subtitle: "Loaded US (USD) & India (INR) profiles",
                isSuccess: true
            )
        )
    }

    // MARK: - Multi-Profile Switching & Refresh

    func selectProfile(_ profile: FinanceProfile) async {
        guard profile.id != activeProfile.id else {
            isShowingProfileSwitcher = false
            return
        }

        // Clear any open form/scanner sheets so stale account/category IDs can never cross profiles.
        isShowingAddTransaction = false
        isShowingReceiptScanner = false
        isShowingVoiceEntry = false
        pendingFormDraft = nil
        isShowingProfileSwitcher = false

        activeProfile = profile
        if !isDemoMode {
            storage.saveActiveProfileId(profile.id)
        }

        if isDemoMode {
            showToast(
                ToastBanner(
                    title: "Switched to \(profile.name)",
                    subtitle: "\(profile.currencySymbol) \(profile.currency.uppercased()) • \(profile.mobileInboxFileName)",
                    isSuccess: true
                )
            )
            return
        }

        await refreshActiveProfileCatalogOnly()
        showToast(
            ToastBanner(
                title: "Switched to \(profile.name)",
                subtitle: "\(profile.currencySymbol) \(profile.currency.uppercased()) • \(profile.mobileInboxFileName)",
                isSuccess: true
            )
        )
    }

    func refreshCatalog() async {
        await refreshProfilesAndCatalog()
    }

    func refreshProfilesAndCatalog() async {
        guard currentUser != nil, !isBusy else { return }

        if isDemoMode {
            let nowISO = ISO8601DateFormatter().string(from: Date())
            let base = activeProfile.id == FinanceProfile.sampleIndia.id ? MobileCatalog.sampleIndia : MobileCatalog.sample
            catalogsByProfileId[activeProfile.id] = MobileCatalog(
                schemaVersion: base.schemaVersion,
                updatedAt: nowISO,
                currency: base.currency,
                profileId: activeProfile.id,
                profileName: activeProfile.name,
                accounts: base.accounts,
                categories: base.categories
            )
            showToast(
                ToastBanner(
                    title: "\(activeProfile.name) Refreshed",
                    subtitle: "\(base.accounts.count) accounts • \(base.categories.count) categories",
                    isSuccess: true
                )
            )
            return
        }

        await loadProfilesAndCatalogFromDrive()
    }

    // MARK: - Transaction Saving (Strict Per-Profile Isolation)

    func openAddTransaction(with draft: NaturalLanguageTransactionDraft? = nil) {
        pendingFormDraft = draft
        isShowingAddTransaction = true
    }

    func saveTransaction(_ transaction: MobileTransaction) async throws {
        try await saveTransactions([transaction])
    }

    func saveTransactions(_ transactions: [MobileTransaction]) async throws {
        guard !transactions.isEmpty else { return }

        // Snapshot target profile at save invocation so switching cannot cross-contaminate files.
        let targetProfile = activeProfile
        let totalAmount = transactions.reduce(0.0) { $0 + $1.amount }
        let formattedAmount = targetProfile.formatAmount(totalAmount)
        let summarySubtitle: String = transactions.count == 1
            ? "\(transactions[0].merchant) • \(formattedAmount)"
            : "\(transactions.count) transactions • \(formattedAmount)"

        if isDemoMode {
            let existing = demoTransactionsByProfileId[targetProfile.id] ?? []
            demoTransactionsByProfileId[targetProfile.id] = MobileTransactionsInbox.merge(
                existing: existing,
                incoming: transactions
            )
            showToast(
                ToastBanner(
                    title: "Saved to \(targetProfile.name)",
                    subtitle: summarySubtitle,
                    isSuccess: true
                )
            )
            return
        }

        do {
            let accessToken = try await authService.validAccessToken()
            let targetFolderId = try await resolveFolderId(accessToken: accessToken)

            let updatedInbox = try await driveService.appendTransactions(
                transactions,
                fileName: targetProfile.mobileInboxFileName,
                folderId: targetFolderId,
                accessToken: accessToken
            )
            remoteInboxCountsByProfileId[targetProfile.id] = updatedInbox.transactions.count

            showToast(
                ToastBanner(
                    title: transactions.count == 1
                        ? "Saved to \(targetProfile.name)"
                        : "\(transactions.count) Saved to \(targetProfile.name)",
                    subtitle: summarySubtitle,
                    isSuccess: true
                )
            )
        } catch let urlError as URLError {
            // Network unavailable: queue strictly under targetProfile.id so it never leaks to another profile.
            let queued = storage.enqueueOfflineTransactions(transactions, forProfileId: targetProfile.id)
            offlineQueuesByProfileId[targetProfile.id] = queued
            showToast(
                ToastBanner(
                    title: "Saved Offline (\(targetProfile.name))",
                    subtitle: "\(summarySubtitle) • \(urlError.localizedDescription)",
                    isSuccess: true
                )
            )
        }
    }

    func signOut() {
        if !isDemoMode {
            authService.signOut()
            storage.clearAll()
        }
        isDemoMode = false
        currentUser = nil
        folderId = nil
        profiles = [.defaultPrimary]
        activeProfile = .defaultPrimary
        catalogsByProfileId = [:]
        remoteInboxCountsByProfileId = [:]
        offlineQueuesByProfileId = [:]
        demoTransactionsByProfileId = [:]

        isShowingAddTransaction = false
        isShowingReceiptScanner = false
        isShowingVoiceEntry = false
        isShowingProfileSwitcher = false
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

    // MARK: - Private Drive Sync Helpers

    private func loadProfilesAndCatalogFromDrive() async {
        isBusy = true
        defer {
            isBusy = false
            loadingStepText = nil
        }

        await performDriveSync()
    }

    private func performDriveSync() async {
        do {
            loadingStepText = "Authorizing Google Drive..."
            let accessToken = try await authService.validAccessToken()
            let resolvedFolderId = try await resolveFolderId(accessToken: accessToken)

            loadingStepText = "Loading profiles.json..."
            let fetchedProfiles = try await driveService.fetchProfiles(
                folderId: resolvedFolderId,
                accessToken: accessToken
            )
            profiles = fetchedProfiles
            storage.saveCachedProfiles(fetchedProfiles)

            // Re-resolve active profile; fall back to first active profile if deleted/missing.
            let desiredId = activeProfile.id
            if let matched = fetchedProfiles.first(where: { $0.id == desiredId }) {
                activeProfile = matched
            } else if let fallback = fetchedProfiles.first {
                activeProfile = fallback
                storage.saveActiveProfileId(fallback.id)
            }

            // Flush any offline-queued transactions strictly to each profile's own inbox file.
            await flushOfflineQueues(folderId: resolvedFolderId, accessToken: accessToken)

            try await syncCatalogAndCount(
                for: activeProfile,
                folderId: resolvedFolderId,
                accessToken: accessToken
            )
        } catch {
            presentError(title: "Drive Sync Error", error: error)
        }
    }

    private func refreshActiveProfileCatalogOnly() async {
        guard currentUser != nil, !isBusy else { return }
        isBusy = true
        defer {
            isBusy = false
            loadingStepText = nil
        }

        do {
            let accessToken = try await authService.validAccessToken()
            let resolvedFolderId = try await resolveFolderId(accessToken: accessToken)
            await flushOfflineQueues(folderId: resolvedFolderId, accessToken: accessToken)
            try await syncCatalogAndCount(
                for: activeProfile,
                folderId: resolvedFolderId,
                accessToken: accessToken
            )
        } catch {
            if catalogsByProfileId[activeProfile.id] == nil {
                presentError(title: "Profile Sync Error", error: error)
            }
        }
    }

    private func syncCatalogAndCount(
        for profile: FinanceProfile,
        folderId: String,
        accessToken: String
    ) async throws {
        loadingStepText = "Downloading \(profile.mobileCatalogFileName)..."
        let fetchedCatalog = try await driveService.fetchCatalog(
            for: profile,
            folderId: folderId,
            accessToken: accessToken
        )
        catalogsByProfileId[profile.id] = fetchedCatalog
        storage.saveCachedCatalog(fetchedCatalog, forProfileId: profile.id)

        loadingStepText = "Checking \(profile.mobileInboxFileName)..."
        remoteInboxCountsByProfileId[profile.id] = (try? await driveService.fetchPendingTransactionsCount(
            fileName: profile.mobileInboxFileName,
            folderId: folderId,
            accessToken: accessToken
        )) ?? 0
    }

    private func flushOfflineQueues(folderId: String, accessToken: String) async {
        let queues = offlineQueuesByProfileId
        for (profileId, queuedTransactions) in queues where !queuedTransactions.isEmpty {
            guard let targetProfile = profiles.first(where: { $0.id == profileId }) else {
                // Profile was deleted in Web App; do not upload its orphaned queue to another profile.
                continue
            }
            loadingStepText = "Syncing \(queuedTransactions.count) queued for \(targetProfile.name)..."
            do {
                let updated = try await driveService.appendTransactions(
                    queuedTransactions,
                    fileName: targetProfile.mobileInboxFileName,
                    folderId: folderId,
                    accessToken: accessToken
                )
                storage.clearOfflineQueue(forProfileId: profileId)
                offlineQueuesByProfileId.removeValue(forKey: profileId)
                remoteInboxCountsByProfileId[profileId] = updated.transactions.count
            } catch {
                // Leave failed queue intact for retry on next sync.
            }
        }
    }

    private func resolveFolderId(accessToken: String) async throws -> String {
        if let existingFolderId = folderId {
            return existingFolderId
        }
        loadingStepText = "Locating PersonalFinanceApp folder..."
        let resolved = try await driveService.locatePersonalFinanceFolderId(accessToken: accessToken)
        folderId = resolved
        return resolved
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
        let suite = UserDefaults(suiteName: "preview.appviewmodel") ?? .standard
        let storage = ProfileStorageService(defaults: suite)
        storage.clearAll()

        let vm = AppViewModel(
            authService: MockGoogleAuthService(),
            driveService: MockGoogleDriveService(),
            storage: storage
        )
        vm.currentUser = AuthenticatedGoogleUser(
            userID: "preview-user",
            email: "alex@example.com",
            givenName: "Alex",
            fullName: "Alex Morgan"
        )
        vm.folderId = "preview-folder-id"
        vm.profiles = [.sampleUS, .sampleIndia]
        vm.activeProfile = .sampleUS
        vm.catalogsByProfileId = [
            FinanceProfile.sampleUS.id: .sample,
            FinanceProfile.sampleIndia.id: .sampleIndia
        ]
        vm.remoteInboxCountsByProfileId = [FinanceProfile.sampleUS.id: 2]
        vm.isRestoringSession = false
        return vm
    }
}

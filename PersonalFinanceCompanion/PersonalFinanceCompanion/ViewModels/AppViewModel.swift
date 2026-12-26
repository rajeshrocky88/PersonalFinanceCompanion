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

    var pendingInboxCount: Int {
        (remoteInboxCountsByProfileId[activeProfile.id] ?? 0) + activeOfflineQueue.count
    }

    var isAuthenticatedAndSynced: Bool {
        currentUser != nil && catalog != nil
    }

    var hasIncompleteSyncAfterAuth: Bool {
        currentUser != nil && catalog == nil && !isBusy && !isRestoringSession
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
        } catch GoogleAuthError.missingClientID, GoogleAuthError.sdkNotLinked {
            // Leave on LoginView until configured or user taps Sign In.
        } catch {
            presentError(title: "Sign-In Unavailable", error: error)
        }
    }

    func signIn() async {
        guard !isBusy else { return }
        isBusy = true
        loadingStepText = "Signing in with Google…"

        defer {
            isBusy = false
            loadingStepText = nil
        }

        do {
            let user = try await authService.signIn()
            currentUser = user
            await performDriveSync()
        } catch GoogleAuthError.cancelled {
            // User dismissed Google sign-in sheet; no alert needed.
        } catch {
            presentError(title: "Sign-In Failed", error: error)
        }
    }

    // MARK: - Multi-Profile Switching & Refresh

    func selectProfile(_ profile: FinanceProfile) async {
        guard profile.id != activeProfile.id else {
            isShowingProfileSwitcher = false
            return
        }

        // Clear any open entry sheets so stale account/category IDs can never cross profiles.
        isShowingAddTransaction = false
        isShowingReceiptScanner = false
        isShowingVoiceEntry = false
        pendingFormDraft = nil
        isShowingProfileSwitcher = false

        activeProfile = profile
        storage.saveActiveProfileId(profile.id)

        await refreshActiveProfileCatalogOnly()
        showToast(
            ToastBanner(
                title: "Switched to \(profile.name)",
                subtitle: "\(profile.currencySymbol) \(profile.currency.uppercased())",
                isSuccess: true
            )
        )
    }

    func refreshCatalog() async {
        await refreshProfilesAndCatalog()
    }

    func refreshProfilesAndCatalog() async {
        guard currentUser != nil, !isBusy else { return }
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
        } catch is URLError {
            // Network unavailable: queue strictly under targetProfile.id so it never leaks to another profile.
            let queued = storage.enqueueOfflineTransactions(transactions, forProfileId: targetProfile.id)
            offlineQueuesByProfileId[targetProfile.id] = queued
            showToast(
                ToastBanner(
                    title: "Saved Offline",
                    subtitle: "Will sync to \(targetProfile.name) when online",
                    isSuccess: true
                )
            )
        }
    }

    func signOut() {
        authService.signOut()
        storage.clearAll()

        currentUser = nil
        folderId = nil
        profiles = [.defaultPrimary]
        activeProfile = .defaultPrimary
        catalogsByProfileId = [:]
        remoteInboxCountsByProfileId = [:]
        offlineQueuesByProfileId = [:]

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
            loadingStepText = "Connecting to Google Drive…"
            let accessToken = try await authService.validAccessToken()
            let resolvedFolderId = try await resolveFolderId(accessToken: accessToken)

            loadingStepText = "Loading your profiles…"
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
            presentError(title: "Sync Unavailable", error: error)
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
                presentError(title: "Sync Unavailable", error: error)
            }
        }
    }

    private func syncCatalogAndCount(
        for profile: FinanceProfile,
        folderId: String,
        accessToken: String
    ) async throws {
        loadingStepText = "Syncing accounts & categories…"
        let fetchedCatalog = try await driveService.fetchCatalog(
            for: profile,
            folderId: folderId,
            accessToken: accessToken
        )
        catalogsByProfileId[profile.id] = fetchedCatalog
        storage.saveCachedCatalog(fetchedCatalog, forProfileId: profile.id)

        loadingStepText = "Syncing pending transactions…"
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
            loadingStepText = "Syncing \(queuedTransactions.count) queued for \(targetProfile.name)…"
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
        loadingStepText = "Connecting to Google Drive…"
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

#if DEBUG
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
#endif

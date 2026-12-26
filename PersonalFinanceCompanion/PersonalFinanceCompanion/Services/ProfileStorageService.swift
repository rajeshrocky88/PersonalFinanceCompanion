import Foundation

protocol ProfileStoring: Sendable {
    func loadActiveProfileId() -> String
    func saveActiveProfileId(_ id: String)

    func loadCachedProfiles() -> [FinanceProfile]
    func saveCachedProfiles(_ profiles: [FinanceProfile])

    func loadCachedCatalogs() -> [String: MobileCatalog]
    func saveCachedCatalog(_ catalog: MobileCatalog, forProfileId profileId: String)

    func loadOfflineQueues() -> [String: [MobileTransaction]]
    @discardableResult
    func enqueueOfflineTransactions(_ transactions: [MobileTransaction], forProfileId profileId: String) -> [MobileTransaction]
    func clearOfflineQueue(forProfileId profileId: String)

    func clearAll()
}

nonisolated final class ProfileStorageService: ProfileStoring, @unchecked Sendable {
    private enum Keys {
        static let activeProfileId = "pfc.activeProfileId"
        static let cachedProfiles = "pfc.cachedProfiles"
        static let cachedCatalogs = "pfc.cachedCatalogsByProfile"
        static let offlineQueues = "pfc.offlineQueuesByProfile"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadActiveProfileId() -> String {
        lock.withLock {
            let saved = defaults.string(forKey: Keys.activeProfileId)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (saved?.isEmpty == false) ? saved! : FinanceProfile.defaultPrimary.id
        }
    }

    func saveActiveProfileId(_ id: String) {
        lock.withLock {
            defaults.set(id, forKey: Keys.activeProfileId)
        }
    }

    func loadCachedProfiles() -> [FinanceProfile] {
        lock.withLock {
            guard let data = defaults.data(forKey: Keys.cachedProfiles),
                  let decoded = try? JSONDecoder().decode([FinanceProfile].self, from: data),
                  !decoded.isEmpty else {
                return [.defaultPrimary]
            }
            return decoded.filter { !$0.isDeleted }
        }
    }

    func saveCachedProfiles(_ profiles: [FinanceProfile]) {
        lock.withLock {
            let activeOnly = profiles.filter { !$0.isDeleted }
            if let data = try? JSONEncoder().encode(activeOnly) {
                defaults.set(data, forKey: Keys.cachedProfiles)
            }
        }
    }

    func loadCachedCatalogs() -> [String: MobileCatalog] {
        lock.withLock {
            guard let data = defaults.data(forKey: Keys.cachedCatalogs),
                  let decoded = try? JSONDecoder().decode([String: MobileCatalog].self, from: data) else {
                return [:]
            }
            return decoded
        }
    }

    func saveCachedCatalog(_ catalog: MobileCatalog, forProfileId profileId: String) {
        lock.withLock {
            var current = loadCachedCatalogsUnlocked()
            current[profileId] = catalog
            if let data = try? JSONEncoder().encode(current) {
                defaults.set(data, forKey: Keys.cachedCatalogs)
            }
        }
    }

    func loadOfflineQueues() -> [String: [MobileTransaction]] {
        lock.withLock {
            loadOfflineQueuesUnlocked()
        }
    }

    @discardableResult
    func enqueueOfflineTransactions(
        _ transactions: [MobileTransaction],
        forProfileId profileId: String
    ) -> [MobileTransaction] {
        lock.withLock {
            var queues = loadOfflineQueuesUnlocked()
            let existing = queues[profileId] ?? []
            let merged = MobileTransactionsInbox.merge(existing: existing, incoming: transactions)
            queues[profileId] = merged
            saveOfflineQueuesUnlocked(queues)
            return merged
        }
    }

    func clearOfflineQueue(forProfileId profileId: String) {
        lock.withLock {
            var queues = loadOfflineQueuesUnlocked()
            queues.removeValue(forKey: profileId)
            saveOfflineQueuesUnlocked(queues)
        }
    }

    func clearAll() {
        lock.withLock {
            defaults.removeObject(forKey: Keys.activeProfileId)
            defaults.removeObject(forKey: Keys.cachedProfiles)
            defaults.removeObject(forKey: Keys.cachedCatalogs)
            defaults.removeObject(forKey: Keys.offlineQueues)
        }
    }

    // MARK: - Unlocked Helpers (caller must hold `lock`)

    private func loadCachedCatalogsUnlocked() -> [String: MobileCatalog] {
        guard let data = defaults.data(forKey: Keys.cachedCatalogs),
              let decoded = try? JSONDecoder().decode([String: MobileCatalog].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func loadOfflineQueuesUnlocked() -> [String: [MobileTransaction]] {
        guard let data = defaults.data(forKey: Keys.offlineQueues),
              let decoded = try? JSONDecoder().decode([String: [MobileTransaction]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveOfflineQueuesUnlocked(_ queues: [String: [MobileTransaction]]) {
        if let data = try? JSONEncoder().encode(queues) {
            defaults.set(data, forKey: Keys.offlineQueues)
        }
    }
}

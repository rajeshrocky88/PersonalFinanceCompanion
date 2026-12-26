import Foundation

// MARK: - Drive Service Protocol & Errors

protocol GoogleDriveServicing: Sendable {
    func locatePersonalFinanceFolderId(accessToken: String) async throws -> String
    func fetchProfiles(folderId: String, accessToken: String) async throws -> [FinanceProfile]
    func fetchCatalog(for profile: FinanceProfile, folderId: String, accessToken: String) async throws -> MobileCatalog
    func fetchPendingTransactionsCount(fileName: String, folderId: String, accessToken: String) async throws -> Int
    func appendTransactions(
        _ transactions: [MobileTransaction],
        fileName: String,
        folderId: String,
        accessToken: String
    ) async throws -> MobileTransactionsInbox
}

extension GoogleDriveServicing {
    func fetchMobileCatalog(folderId: String, accessToken: String) async throws -> MobileCatalog {
        try await fetchCatalog(for: .defaultPrimary, folderId: folderId, accessToken: accessToken)
    }

    func fetchPendingTransactionsCount(folderId: String, accessToken: String) async throws -> Int {
        try await fetchPendingTransactionsCount(
            fileName: FinanceProfile.defaultPrimary.mobileInboxFileName,
            folderId: folderId,
            accessToken: accessToken
        )
    }

    func appendTransaction(
        _ transaction: MobileTransaction,
        folderId: String,
        accessToken: String
    ) async throws -> MobileTransactionsInbox {
        try await appendTransactions(
            [transaction],
            fileName: FinanceProfile.defaultPrimary.mobileInboxFileName,
            folderId: folderId,
            accessToken: accessToken
        )
    }

    func appendTransactions(
        _ transactions: [MobileTransaction],
        folderId: String,
        accessToken: String
    ) async throws -> MobileTransactionsInbox {
        try await appendTransactions(
            transactions,
            fileName: FinanceProfile.defaultPrimary.mobileInboxFileName,
            folderId: folderId,
            accessToken: accessToken
        )
    }
}

enum GoogleDriveError: LocalizedError, Equatable, Sendable {
    case folderNotFound(String)
    case catalogNotFound(String)
    case unauthorized
    case forbidden(String)
    case invalidCatalogData(String)
    case invalidTransactionsData(String)
    case httpError(statusCode: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .folderNotFound:
            return "We couldn't find your synced finance data in Google Drive. Open your web app once to sync, then try again."
        case .catalogNotFound:
            return "Your accounts and categories haven't been synced to Google Drive yet. Sync once from your web app, then try again."
        case .unauthorized:
            return "Your Google session expired. Please sign in again."
        case .forbidden:
            return "Google Drive access is required to sync your data. Please sign in again and grant Drive permission."
        case .invalidCatalogData:
            return "We couldn't read your synced accounts and categories. Please refresh from your web app and try again."
        case .invalidTransactionsData:
            return "We couldn't update your pending Google Drive transactions right now. Please sync from your web app and try again."
        case .httpError:
            return "Unable to connect to Google Drive right now. Please try again in a moment."
        case .invalidResponse:
            return "Unable to reach Google Drive right now. Please try again."
        }
    }
}

// MARK: - Google Drive REST API v3 Client

struct GoogleDriveService: GoogleDriveServicing, Sendable {
    static let folderName = "PersonalFinanceApp"
    static let profilesFileName = "profiles.json"
    static let catalogFileName = "mobile_catalog.json"
    static let transactionsFileName = "mobile_transactions.json"

    private static let filesMetadataBaseURL = "https://www.googleapis.com/drive/v3/files"
    private static let filesUploadBaseURL = "https://www.googleapis.com/upload/drive/v3/files"

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func locatePersonalFinanceFolderId(accessToken: String) async throws -> String {
        let escapedFolder = escapeDriveQueryLiteral(Self.folderName)

        // Prefer PersonalFinanceApp directly under My Drive root.
        let rootQuery = "name = '\(escapedFolder)' and mimeType = 'application/vnd.google-apps.folder' and 'root' in parents and trashed = false"
        if let folder = try await findFirstFile(query: rootQuery, accessToken: accessToken) {
            return folder.id
        }

        // Fallback to any non-trashed folder named PersonalFinanceApp.
        let fallbackQuery = "name = '\(escapedFolder)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"
        if let folder = try await findFirstFile(query: fallbackQuery, accessToken: accessToken) {
            return folder.id
        }

        throw GoogleDriveError.folderNotFound(Self.folderName)
    }

    func fetchProfiles(folderId: String, accessToken: String) async throws -> [FinanceProfile] {
        guard let profilesFile = try await findFile(named: Self.profilesFileName, folderId: folderId, accessToken: accessToken) else {
            // Backward compatibility: single-profile Drive setup without profiles.json
            return [.defaultPrimary]
        }

        let data = try await downloadFileMedia(fileId: profilesFile.id, accessToken: accessToken)
        let manifest: ProfilesManifest
        do {
            manifest = try JSONDecoder().decode(ProfilesManifest.self, from: data)
        } catch {
            throw GoogleDriveError.invalidCatalogData("profiles.json: \(error.localizedDescription)")
        }

        let activeProfiles = manifest.profiles.filter { !$0.isDeleted }
        return activeProfiles.isEmpty ? [.defaultPrimary] : activeProfiles
    }

    func fetchCatalog(
        for profile: FinanceProfile,
        folderId: String,
        accessToken: String
    ) async throws -> MobileCatalog {
        if let catalogFile = try await findFile(
            named: profile.mobileCatalogFileName,
            folderId: folderId,
            accessToken: accessToken
        ) {
            let data = try await downloadFileMedia(fileId: catalogFile.id, accessToken: accessToken)
            do {
                return try JSONDecoder().decode(MobileCatalog.self, from: data)
            } catch {
                throw GoogleDriveError.invalidCatalogData("\(profile.mobileCatalogFileName): \(error.localizedDescription)")
            }
        }

        // Fallback: read-only extraction from the active profile's main web-app database file
        if let dbFile = try await findFile(
            named: profile.dataFileName,
            folderId: folderId,
            accessToken: accessToken
        ) {
            let data = try await downloadFileMedia(fileId: dbFile.id, accessToken: accessToken)
            do {
                let db = try JSONDecoder().decode(WebAppFinanceDatabase.self, from: data)
                return db.toMobileCatalog(for: profile)
            } catch {
                throw GoogleDriveError.invalidCatalogData("\(profile.dataFileName): \(error.localizedDescription)")
            }
        }

        throw GoogleDriveError.catalogNotFound(profile.mobileCatalogFileName)
    }

    func fetchPendingTransactionsCount(
        fileName: String,
        folderId: String,
        accessToken: String
    ) async throws -> Int {
        guard let existingFile = try await findFile(
            named: fileName,
            folderId: folderId,
            accessToken: accessToken
        ) else {
            return 0
        }

        let data = try await downloadFileMedia(fileId: existingFile.id, accessToken: accessToken)
        let inbox = try decodeTransactionsInbox(from: data)
        return inbox.transactions.count
    }

    func appendTransactions(
        _ transactions: [MobileTransaction],
        fileName: String,
        folderId: String,
        accessToken: String
    ) async throws -> MobileTransactionsInbox {
        if transactions.isEmpty {
            if let existingFile = try await findFile(named: fileName, folderId: folderId, accessToken: accessToken) {
                let existingData = try await downloadFileMedia(fileId: existingFile.id, accessToken: accessToken)
                return try decodeTransactionsInbox(from: existingData)
            }
            return MobileTransactionsInbox(transactions: [])
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        let nowISO = ISO8601DateFormatter().string(from: Date())

        if let existingFile = try await findFile(named: fileName, folderId: folderId, accessToken: accessToken) {
            let existingData = try await downloadFileMedia(fileId: existingFile.id, accessToken: accessToken)
            let existingInbox = try decodeTransactionsInbox(from: existingData)
            let merged = MobileTransactionsInbox.merge(
                existing: existingInbox.transactions,
                incoming: transactions
            )
            let updatedInbox = MobileTransactionsInbox(
                schemaVersion: "1.0.0",
                source: "mobile",
                updatedAt: nowISO,
                transactions: merged
            )
            let payload = try encoder.encode(updatedInbox)

            try await updateFileMedia(
                fileId: existingFile.id,
                jsonData: payload,
                accessToken: accessToken
            )
            return updatedInbox
        } else {
            let deduped = MobileTransactionsInbox.merge(existing: [], incoming: transactions)
            let newInbox = MobileTransactionsInbox(
                schemaVersion: "1.0.0",
                source: "mobile",
                updatedAt: nowISO,
                transactions: deduped
            )
            let payload = try encoder.encode(newInbox)

            try await createMultipartJSONFile(
                fileName: fileName,
                parentFolderId: folderId,
                jsonData: payload,
                accessToken: accessToken
            )
            return newInbox
        }
    }

    // MARK: - Private Drive API Helpers

    private func findFile(named fileName: String, folderId: String, accessToken: String) async throws -> DriveFileItem? {
        let escapedName = escapeDriveQueryLiteral(fileName)
        let escapedFolderId = escapeDriveQueryLiteral(folderId)
        let query = "name = '\(escapedName)' and '\(escapedFolderId)' in parents and trashed = false"
        return try await findFirstFile(query: query, accessToken: accessToken)
    }

    private func findFirstFile(query: String, accessToken: String) async throws -> DriveFileItem? {
        guard var components = URLComponents(string: Self.filesMetadataBaseURL) else {
            throw GoogleDriveError.invalidResponse
        }

        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "spaces", value: "drive"),
            URLQueryItem(name: "orderBy", value: "modifiedTime desc"),
            URLQueryItem(name: "fields", value: "files(id,name,modifiedTime)"),
            URLQueryItem(name: "pageSize", value: "10")
        ]

        guard let url = components.url else {
            throw GoogleDriveError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let data = try await execute(request)
        let listResponse = try JSONDecoder().decode(DriveFileListResponse.self, from: data)
        return listResponse.files.first
    }

    private func downloadFileMedia(fileId: String, accessToken: String) async throws -> Data {
        guard var components = URLComponents(string: "\(Self.filesMetadataBaseURL)/\(fileId)") else {
            throw GoogleDriveError.invalidResponse
        }
        components.queryItems = [URLQueryItem(name: "alt", value: "media")]

        guard let url = components.url else {
            throw GoogleDriveError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        return try await execute(request)
    }

    private func updateFileMedia(
        fileId: String,
        jsonData: Data,
        accessToken: String
    ) async throws {
        guard var components = URLComponents(string: "\(Self.filesUploadBaseURL)/\(fileId)") else {
            throw GoogleDriveError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "uploadType", value: "media"),
            URLQueryItem(name: "fields", value: "id,name,modifiedTime")
        ]

        guard let url = components.url else {
            throw GoogleDriveError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData

        _ = try await execute(request)
    }

    private func createMultipartJSONFile(
        fileName: String,
        parentFolderId: String,
        jsonData: Data,
        accessToken: String
    ) async throws {
        guard var components = URLComponents(string: Self.filesUploadBaseURL) else {
            throw GoogleDriveError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "uploadType", value: "multipart"),
            URLQueryItem(name: "fields", value: "id,name,modifiedTime")
        ]

        guard let url = components.url else {
            throw GoogleDriveError.invalidResponse
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        let metadata = DriveCreateFileMetadata(
            name: fileName,
            parents: [parentFolderId],
            mimeType: "application/json"
        )
        let metadataData = try JSONEncoder().encode(metadata)

        var body = Data()
        body.appendUTF8("--\(boundary)\r\n")
        body.appendUTF8("Content-Type: application/json; charset=UTF-8\r\n\r\n")
        body.append(metadataData)
        body.appendUTF8("\r\n--\(boundary)\r\n")
        body.appendUTF8("Content-Type: application/json; charset=UTF-8\r\n\r\n")
        body.append(jsonData)
        body.appendUTF8("\r\n--\(boundary)--\r\n")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        _ = try await execute(request)
    }

    private func decodeTransactionsInbox(from data: Data) throws -> MobileTransactionsInbox {
        if let rawText = String(data: data, encoding: .utf8),
           rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return MobileTransactionsInbox(transactions: [])
        }

        do {
            return try JSONDecoder().decode(MobileTransactionsInbox.self, from: data)
        } catch {
            throw GoogleDriveError.invalidTransactionsData(error.localizedDescription)
        }
    }

    private func execute(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GoogleDriveError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let apiMessage = parseAPIErrorMessage(from: data)
                ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)

            switch httpResponse.statusCode {
            case 401:
                throw GoogleDriveError.unauthorized
            case 403:
                throw GoogleDriveError.forbidden(apiMessage)
            default:
                throw GoogleDriveError.httpError(statusCode: httpResponse.statusCode, message: apiMessage)
            }
        }

        return data
    }

    private func parseAPIErrorMessage(from data: Data) -> String? {
        guard let decoded = try? JSONDecoder().decode(DriveAPIErrorEnvelope.self, from: data) else {
            return nil
        }
        return decoded.error.message
    }

    private func escapeDriveQueryLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
    }
}

// MARK: - Drive REST DTOs

private struct DriveFileListResponse: Decodable {
    let files: [DriveFileItem]
}

private struct DriveFileItem: Decodable {
    let id: String
    let name: String
    let modifiedTime: String?
}

private struct DriveCreateFileMetadata: Encodable {
    let name: String
    let parents: [String]
    let mimeType: String
}

private struct DriveAPIErrorEnvelope: Decodable {
    struct Details: Decodable {
        let code: Int?
        let message: String
    }

    let error: Details
}

private extension Data {
    mutating func appendUTF8(_ string: String) {
        if let data = string.data(using: .utf8) {
            append(data)
        }
    }
}

#if DEBUG
// MARK: - SwiftUI Preview Mock

struct MockGoogleDriveService: GoogleDriveServicing, Sendable {
    var profiles: [FinanceProfile] = [.sampleUS, .sampleIndia]
    var catalogsByProfileId: [String: MobileCatalog] = [
        FinanceProfile.sampleUS.id: .sample,
        FinanceProfile.sampleIndia.id: .sampleIndia
    ]
    var pendingCount: Int = 2

    func locatePersonalFinanceFolderId(accessToken: String) async throws -> String {
        "preview-folder-id"
    }

    func fetchProfiles(folderId: String, accessToken: String) async throws -> [FinanceProfile] {
        profiles
    }

    func fetchCatalog(for profile: FinanceProfile, folderId: String, accessToken: String) async throws -> MobileCatalog {
        catalogsByProfileId[profile.id] ?? .sample
    }

    func fetchPendingTransactionsCount(fileName: String, folderId: String, accessToken: String) async throws -> Int {
        pendingCount
    }

    func appendTransactions(
        _ transactions: [MobileTransaction],
        fileName: String,
        folderId: String,
        accessToken: String
    ) async throws -> MobileTransactionsInbox {
        MobileTransactionsInbox(transactions: transactions)
    }
}
#endif

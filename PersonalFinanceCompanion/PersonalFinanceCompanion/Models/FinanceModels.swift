import Foundation

// MARK: - Native Currency & Locale Formatting

nonisolated enum CurrencyFormatterHelper {
    static func locale(for currencyCode: String) -> Locale {
        switch currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "INR":
            return Locale(identifier: "en_IN")
        case "USD":
            return Locale(identifier: "en_US")
        case "GBP":
            return Locale(identifier: "en_GB")
        case "EUR":
            return Locale(identifier: "en_IE")
        case "CAD":
            return Locale(identifier: "en_CA")
        case "AUD":
            return Locale(identifier: "en_AU")
        default:
            return Locale(identifier: "en_US")
        }
    }

    static func symbol(for currencyCode: String) -> String {
        let upper = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch upper {
        case "USD": return "$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY": return "¥"
        case "CAD": return "CA$"
        case "AUD": return "A$"
        case "INR": return "₹"
        case "CHF": return "CHF"
        default:
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = upper
            if let symbol = formatter.currencySymbol, !symbol.isEmpty {
                return symbol
            }
            return upper.isEmpty ? "$" : upper
        }
    }

    static func format(_ amount: Double, currencyCode: String) -> String {
        let upper = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale(for: upper)
        formatter.currencyCode = upper.isEmpty ? "USD" : upper
        formatter.currencySymbol = symbol(for: upper)
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2

        let raw = formatter.string(from: NSNumber(value: amount))
            ?? "\(symbol(for: upper))\(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount))"

        return raw
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "\u{202F}", with: "")
    }
}

// MARK: - Multi-Profile Manifest Models (profiles.json)

struct ProfilesManifest: Codable, Equatable, Sendable {
    let schemaVersion: String
    let profiles: [FinanceProfile]

    init(schemaVersion: String = "1.0.0", profiles: [FinanceProfile]) {
        self.schemaVersion = schemaVersion
        self.profiles = profiles
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? "1.0.0"
        profiles = try container.decodeIfPresent([FinanceProfile].self, forKey: .profiles) ?? []
    }
}

struct FinanceProfile: Identifiable, Hashable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let currency: String
    let color: String?
    let dataFileName: String
    let mobileCatalogFileName: String
    let mobileInboxFileName: String
    let createdAt: String?
    let updatedAt: String?
    let isDeleted: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case currency
        case color
        case dataFileName
        case mobileCatalogFileName
        case mobileInboxFileName
        case createdAt
        case updatedAt
        case isDeleted
    }

    init(
        id: String,
        name: String,
        currency: String,
        color: String? = "#2563EB",
        dataFileName: String,
        mobileCatalogFileName: String,
        mobileInboxFileName: String,
        createdAt: String? = nil,
        updatedAt: String? = nil,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.currency = currency
        self.color = color
        self.dataFileName = dataFileName
        self.mobileCatalogFileName = mobileCatalogFileName
        self.mobileInboxFileName = mobileInboxFileName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = try container.decode(String.self, forKey: .id)
        id = decodedId
        name = try container.decode(String.self, forKey: .name)
        currency = try container.decodeIfPresent(String.self, forKey: .currency) ?? "USD"
        color = try container.decodeIfPresent(String.self, forKey: .color) ?? "#2563EB"
        let suffix = decodedId == "default" ? "" : "_\(decodedId)"
        dataFileName = try container.decodeIfPresent(String.self, forKey: .dataFileName)
            ?? "finance_data\(suffix).json"
        mobileCatalogFileName = try container.decodeIfPresent(String.self, forKey: .mobileCatalogFileName)
            ?? "mobile_catalog\(suffix).json"
        mobileInboxFileName = try container.decodeIfPresent(String.self, forKey: .mobileInboxFileName)
            ?? "mobile_transactions\(suffix).json"
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
    }

    var displayColorHex: String {
        let trimmed = (color ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "#2563EB" : trimmed
    }

    var currencySymbol: String {
        CurrencyFormatterHelper.symbol(for: currency)
    }

    func formatAmount(_ amount: Double) -> String {
        CurrencyFormatterHelper.format(amount, currencyCode: currency)
    }

    static let defaultPrimary = FinanceProfile(
        id: "default",
        name: "Primary",
        currency: "USD",
        color: "#2563EB",
        dataFileName: "finance_data.json",
        mobileCatalogFileName: "mobile_catalog.json",
        mobileInboxFileName: "mobile_transactions.json"
    )

    static let sampleUS = FinanceProfile(
        id: "default",
        name: "US Finances",
        currency: "USD",
        color: "#2563EB",
        dataFileName: "finance_data.json",
        mobileCatalogFileName: "mobile_catalog.json",
        mobileInboxFileName: "mobile_transactions.json"
    )

    static let sampleIndia = FinanceProfile(
        id: "8b3f1c20-4a2e-4f10-9c12-123456789abc",
        name: "India Finances",
        currency: "INR",
        color: "#10B981",
        dataFileName: "finance_data_8b3f1c20-4a2e-4f10-9c12-123456789abc.json",
        mobileCatalogFileName: "mobile_catalog_8b3f1c20-4a2e-4f10-9c12-123456789abc.json",
        mobileInboxFileName: "mobile_transactions_8b3f1c20-4a2e-4f10-9c12-123456789abc.json"
    )
}

// MARK: - Catalog Models (mobile_catalog*.json)

struct MobileCatalog: Codable, Equatable, Sendable {
    let schemaVersion: String
    let updatedAt: String
    let currency: String
    let profileId: String?
    let profileName: String?
    let accounts: [CatalogAccount]
    let categories: [CatalogCategory]

    init(
        schemaVersion: String,
        updatedAt: String,
        currency: String,
        profileId: String? = nil,
        profileName: String? = nil,
        accounts: [CatalogAccount],
        categories: [CatalogCategory]
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.currency = currency
        self.profileId = profileId
        self.profileName = profileName
        self.accounts = accounts
        self.categories = categories
    }

    var currencySymbol: String {
        CurrencyFormatterHelper.symbol(for: currency)
    }

    func formatAmount(_ amount: Double) -> String {
        CurrencyFormatterHelper.format(amount, currencyCode: currency)
    }

    var formattedUpdatedAt: String {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let standardFormatter = ISO8601DateFormatter()
        standardFormatter.formatOptions = [.withInternetDateTime]

        guard let parsedDate = fractionalFormatter.date(from: updatedAt)
            ?? standardFormatter.date(from: updatedAt) else {
            return updatedAt
        }

        let displayFormatter = DateFormatter()
        displayFormatter.dateStyle = .medium
        displayFormatter.timeStyle = .short
        return displayFormatter.string(from: parsedDate)
    }

    var expenseCategories: [CatalogCategory] {
        categories.filter { $0.type.lowercased() == "expense" }
    }

    var incomeCategories: [CatalogCategory] {
        categories.filter { $0.type.lowercased() == "income" }
    }

    func categories(for transactionType: TransactionType) -> [CatalogCategory] {
        switch transactionType {
        case .debit:
            return expenseCategories
        case .credit:
            return incomeCategories
        case .transfer:
            return []
        }
    }
}

struct CatalogAccount: Identifiable, Hashable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let type: String
    let institution: String?

    var displayLabel: String {
        if let institution {
            let trimmed = institution.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return "\(name) — \(trimmed)"
            }
        }
        return name
    }

    var formattedType: String {
        type
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}

struct CatalogCategory: Identifiable, Hashable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let type: String
    let budgetGroup: String?
    let color: String?
    let icon: String?

    var sfSymbolName: String {
        switch icon?.lowercased() {
        case "shopping-cart":
            return "cart.fill"
        case "briefcase":
            return "briefcase.fill"
        case "arrow-left-right":
            return "arrow.left.arrow.right"
        case "utensils":
            return "fork.knife"
        case "home":
            return "house.fill"
        case "car":
            return "car.fill"
        case "credit-card":
            return "creditcard.fill"
        case "coffee":
            return "cup.and.saucer.fill"
        case "plane":
            return "airplane"
        case "heart-pulse":
            return "heart.fill"
        case "zap":
            return "bolt.fill"
        case "wallet":
            return "wallet.bifold.fill"
        case "gift":
            return "gift.fill"
        case "landmark":
            return "building.columns.fill"
        case "indian-rupee":
            return "indianrupeesign.circle.fill"
        default:
            return "tag.fill"
        }
    }
}

// MARK: - Read-Only Fallback Database Decoder (finance_data*.json)

struct WebAppFinanceDatabase: Decodable, Sendable {
    struct Metadata: Decodable, Sendable {
        let schemaVersion: String?
        let currency: String?
        let updatedAt: String?
    }

    struct RawAccount: Decodable, Sendable {
        let id: String
        let name: String
        let type: String
        let institution: String?
        let isDeleted: Bool?
    }

    struct RawCategory: Decodable, Sendable {
        let id: String
        let name: String
        let type: String
        let budgetGroup: String?
        let color: String?
        let icon: String?
        let isDeleted: Bool?
    }

    let metadata: Metadata?
    let schemaVersion: String?
    let currency: String?
    let updatedAt: String?
    let accounts: [RawAccount]?
    let categories: [RawCategory]?

    func toMobileCatalog(for profile: FinanceProfile) -> MobileCatalog {
        let activeAccounts = (accounts ?? [])
            .filter { !($0.isDeleted ?? false) }
            .map {
                CatalogAccount(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    institution: $0.institution
                )
            }

        let activeCategories = (categories ?? [])
            .filter { !($0.isDeleted ?? false) }
            .map {
                CatalogCategory(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    budgetGroup: $0.budgetGroup,
                    color: $0.color,
                    icon: $0.icon
                )
            }

        return MobileCatalog(
            schemaVersion: metadata?.schemaVersion ?? schemaVersion ?? "1.0.0",
            updatedAt: metadata?.updatedAt ?? updatedAt ?? ISO8601DateFormatter().string(from: Date()),
            currency: metadata?.currency ?? currency ?? profile.currency,
            profileId: profile.id,
            profileName: profile.name,
            accounts: activeAccounts,
            categories: activeCategories
        )
    }
}

// MARK: - Transaction Inbox Models (mobile_transactions*.json)

enum TransactionType: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
    case debit
    case credit
    case transfer

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .debit:
            return "Expense"
        case .credit:
            return "Income"
        case .transfer:
            return "Transfer"
        }
    }
}

enum TransferMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case internalTransfer = "internal"
    case externalTransfer = "external"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .internalTransfer:
            return "Internal Transfer"
        case .externalTransfer:
            return "External Transfer"
        }
    }
}

enum TransferDirection: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
    case debit
    case credit

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .debit:
            return "Outgoing (Debit)"
        case .credit:
            return "Incoming (Credit)"
        }
    }
}

struct MobileTransactionsInbox: Codable, Equatable, Sendable {
    let schemaVersion: String
    let source: String
    let updatedAt: String
    let transactions: [MobileTransaction]

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case source
        case updatedAt
        case transactions
    }

    init(
        schemaVersion: String = "1.0.0",
        source: String = "mobile",
        updatedAt: String = ISO8601DateFormatter().string(from: Date()),
        transactions: [MobileTransaction]
    ) {
        self.schemaVersion = schemaVersion
        self.source = source
        self.updatedAt = updatedAt
        self.transactions = transactions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? "1.0.0"
        source = try container.decodeIfPresent(String.self, forKey: .source) ?? "mobile"
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
            ?? ISO8601DateFormatter().string(from: Date())
        transactions = try container.decodeIfPresent([MobileTransaction].self, forKey: .transactions) ?? []
    }

    static func merge(
        existing: [MobileTransaction],
        incoming: [MobileTransaction]
    ) -> [MobileTransaction] {
        var seenIds = Set<String>()
        var result: [MobileTransaction] = []
        for tx in existing + incoming {
            if seenIds.insert(tx.id).inserted {
                result.append(tx)
            }
        }
        return result
    }
}

struct MobileTransaction: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let date: String
    let type: TransactionType
    let transferDirection: String?
    let amount: Double
    let merchant: String
    let accountId: String?
    let accountName: String
    let categoryName: String?
    let toAccountId: String?
    let toAccountName: String?
    let notes: String?

    enum CodingKeys: String, CodingKey {
        case id
        case date
        case type
        case transferDirection
        case amount
        case merchant
        case accountId
        case accountName
        case categoryName
        case toAccountId
        case toAccountName
        case notes
    }

    init(
        id: String,
        date: String,
        type: TransactionType,
        transferDirection: String? = nil,
        amount: Double,
        merchant: String,
        accountId: String? = nil,
        accountName: String,
        categoryName: String? = nil,
        toAccountId: String? = nil,
        toAccountName: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.date = date
        self.type = type
        self.transferDirection = transferDirection
        self.amount = amount
        self.merchant = merchant
        self.accountId = accountId
        self.accountName = accountName
        self.categoryName = categoryName
        self.toAccountId = toAccountId
        self.toAccountName = toAccountName
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        date = try container.decode(String.self, forKey: .date)
        type = try container.decode(TransactionType.self, forKey: .type)
        transferDirection = try container.decodeIfPresent(String.self, forKey: .transferDirection)
        amount = try container.decode(Double.self, forKey: .amount)
        merchant = try container.decode(String.self, forKey: .merchant)
        accountId = try container.decodeIfPresent(String.self, forKey: .accountId)
        accountName = try container.decode(String.self, forKey: .accountName)
        categoryName = try container.decodeIfPresent(String.self, forKey: .categoryName)
        toAccountId = try container.decodeIfPresent(String.self, forKey: .toAccountId)
        toAccountName = try container.decodeIfPresent(String.self, forKey: .toAccountName)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(date, forKey: .date)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(transferDirection, forKey: .transferDirection)

        let formattedAmount = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
        if let decimalAmount = Decimal(string: formattedAmount, locale: Locale(identifier: "en_US_POSIX")) {
            try container.encode(decimalAmount, forKey: .amount)
        } else {
            try container.encode(amount, forKey: .amount)
        }

        try container.encode(merchant, forKey: .merchant)
        try container.encodeIfPresent(accountId, forKey: .accountId)
        try container.encode(accountName, forKey: .accountName)
        try container.encodeIfPresent(categoryName, forKey: .categoryName)
        try container.encodeIfPresent(toAccountId, forKey: .toAccountId)
        try container.encodeIfPresent(toAccountName, forKey: .toAccountName)
        try container.encodeIfPresent(notes, forKey: .notes)
    }
}

// MARK: - Date Formatting Helper

enum TransactionDateFormatter {
    private static func makeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    static func string(from date: Date) -> String {
        makeFormatter().string(from: date)
    }

    static func date(from string: String) -> Date? {
        makeFormatter().date(from: string)
    }
}

// MARK: - Preview Sample Fixtures

extension MobileCatalog {
    static let sample = MobileCatalog(
        schemaVersion: "1.0.0",
        updatedAt: "2026-12-18T18:45:00Z",
        currency: "USD",
        profileId: FinanceProfile.sampleUS.id,
        profileName: FinanceProfile.sampleUS.name,
        accounts: [
            CatalogAccount(
                id: "11111111-1111-4111-8111-111111111101",
                name: "Free Checking (...6777)",
                type: "checking",
                institution: "Chase Bank"
            ),
            CatalogAccount(
                id: "11111111-1111-4111-8111-111111111103",
                name: "CREDIT CARD (...6922)",
                type: "credit_card",
                institution: "Chase Sapphire"
            )
        ],
        categories: [
            CatalogCategory(
                id: "22222222-2222-4222-8222-222222222205",
                name: "Groceries",
                type: "expense",
                budgetGroup: "flexible",
                color: "#10B981",
                icon: "shopping-cart"
            ),
            CatalogCategory(
                id: "22222222-2222-4222-8222-222222222215",
                name: "Paychecks",
                type: "income",
                budgetGroup: "non_monthly",
                color: "#22C55E",
                icon: "briefcase"
            ),
            CatalogCategory(
                id: "22222222-2222-4222-8222-222222222217",
                name: "Credit Card Payment",
                type: "transfer",
                budgetGroup: "non_monthly",
                color: "#0EA5E9",
                icon: "arrow-left-right"
            )
        ]
    )

    static let sampleIndia = MobileCatalog(
        schemaVersion: "1.0.0",
        updatedAt: "2026-12-26T10:20:00.000Z",
        currency: "INR",
        profileId: FinanceProfile.sampleIndia.id,
        profileName: FinanceProfile.sampleIndia.name,
        accounts: [
            CatalogAccount(
                id: "33333333-3333-4333-8333-333333333301",
                name: "HDFC Savings (...4412)",
                type: "savings",
                institution: "HDFC Bank"
            ),
            CatalogAccount(
                id: "33333333-3333-4333-8333-333333333302",
                name: "ICICI Coral Card (...8821)",
                type: "credit_card",
                institution: "ICICI Bank"
            )
        ],
        categories: [
            CatalogCategory(
                id: "44444444-4444-4444-8444-444444444401",
                name: "Home / Loan EMI",
                type: "expense",
                budgetGroup: "fixed",
                color: "#4F46E5",
                icon: "landmark"
            ),
            CatalogCategory(
                id: "44444444-4444-4444-8444-444444444402",
                name: "Groceries",
                type: "expense",
                budgetGroup: "flexible",
                color: "#10B981",
                icon: "shopping-cart"
            ),
            CatalogCategory(
                id: "44444444-4444-4444-8444-444444444403",
                name: "Salary",
                type: "income",
                budgetGroup: "non_monthly",
                color: "#22C55E",
                icon: "briefcase"
            )
        ]
    )
}

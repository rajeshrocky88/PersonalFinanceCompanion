import Foundation

// MARK: - Catalog Models (mobile_catalog.json)

struct MobileCatalog: Codable, Equatable, Sendable {
    let schemaVersion: String
    let updatedAt: String
    let currency: String
    let accounts: [CatalogAccount]
    let categories: [CatalogCategory]

    var currencySymbol: String {
        let upper = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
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
        default:
            return "tag.fill"
        }
    }
}

// MARK: - Transaction Inbox Models (mobile_transactions.json)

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
    let transactions: [MobileTransaction]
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

// MARK: - Preview Sample Fixture

extension MobileCatalog {
    static let sample = MobileCatalog(
        schemaVersion: "1.0.0",
        updatedAt: "2026-12-18T18:45:00Z",
        currency: "USD",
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
}

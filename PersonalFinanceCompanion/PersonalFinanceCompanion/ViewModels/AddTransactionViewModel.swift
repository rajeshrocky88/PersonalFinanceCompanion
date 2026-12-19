import Foundation
import Observation

enum TransactionValidationError: LocalizedError, Equatable, Sendable {
    case invalidAmount
    case emptyMerchant
    case missingAccount
    case missingCategory
    case missingDestinationAccount
    case identicalTransferAccounts

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "Please enter a valid amount greater than 0."
        case .emptyMerchant:
            return "Please enter a merchant or description."
        case .missingAccount:
            return "Please select an account."
        case .missingCategory:
            return "Please select a category."
        case .missingDestinationAccount:
            return "Please select a destination account for this internal transfer."
        case .identicalTransferAccounts:
            return "Source and destination accounts must be different."
        }
    }
}

@MainActor
@Observable
final class AddTransactionViewModel {
    let catalog: MobileCatalog

    var date: Date
    var type: TransactionType {
        didSet {
            guard oldValue != type else { return }
            syncDefaultsForTransactionType()
        }
    }
    var amountText: String = ""
    var merchant: String = ""
    var selectedAccountId: String {
        didSet {
            guard oldValue != selectedAccountId else { return }
            ensureDistinctDestinationAccount()
        }
    }
    var selectedCategoryName: String
    var transferMode: TransferMode = .internalTransfer
    var selectedToAccountId: String
    var transferDirection: TransferDirection = .debit
    var notes: String = ""

    var isSubmitting: Bool = false
    var errorMessage: String?

    init(
        catalog: MobileCatalog,
        initialDate: Date = Date(),
        initialDraft: NaturalLanguageTransactionDraft? = nil
    ) {
        self.catalog = catalog
        self.date = initialDate
        self.type = .debit

        let initialAccountId = catalog.accounts.first?.id ?? ""
        self.selectedAccountId = initialAccountId
        self.selectedCategoryName = catalog.categories(for: .debit).first?.name ?? ""
        self.selectedToAccountId = catalog.accounts.first(where: { $0.id != initialAccountId })?.id ?? ""

        if let initialDraft {
            applyDraft(initialDraft)
        }
    }

    func applyDraft(_ draft: NaturalLanguageTransactionDraft) {
        date = draft.date
        type = draft.type
        if draft.amount > 0 {
            amountText = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), draft.amount)
        }
        merchant = draft.merchant
        if catalog.accounts.contains(where: { $0.id == draft.accountId }) {
            selectedAccountId = draft.accountId
        }
        notes = draft.notes

        switch draft.type {
        case .debit, .credit:
            if filteredCategories.contains(where: { $0.name == draft.categoryName }) {
                selectedCategoryName = draft.categoryName
            }
        case .transfer:
            transferMode = draft.transferMode
            transferDirection = draft.transferDirection
            if availableDestinationAccounts.contains(where: { $0.id == draft.toAccountId }) {
                selectedToAccountId = draft.toAccountId
            }
        }
    }

    var currencySymbol: String {
        catalog.currencySymbol
    }

    var formattedDate: String {
        TransactionDateFormatter.string(from: date)
    }

    var selectedAccount: CatalogAccount? {
        catalog.accounts.first(where: { $0.id == selectedAccountId })
    }

    var filteredCategories: [CatalogCategory] {
        catalog.categories(for: type)
    }

    var selectedCategory: CatalogCategory? {
        filteredCategories.first(where: { $0.name == selectedCategoryName })
    }

    var availableDestinationAccounts: [CatalogAccount] {
        catalog.accounts.filter { $0.id != selectedAccountId }
    }

    var selectedToAccount: CatalogAccount? {
        availableDestinationAccounts.first(where: { $0.id == selectedToAccountId })
    }

    var parsedAmount: Double? {
        let stripped = amountText
            .replacingOccurrences(of: currencySymbol, with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !stripped.isEmpty,
              let value = Double(stripped),
              value.isFinite,
              value > 0 else {
            return nil
        }

        return (value * 100).rounded() / 100
    }

    var validationIssue: TransactionValidationError? {
        guard parsedAmount != nil else {
            return .invalidAmount
        }
        guard !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .emptyMerchant
        }
        guard let sourceAccount = selectedAccount else {
            return .missingAccount
        }

        switch type {
        case .debit, .credit:
            guard filteredCategories.contains(where: { $0.name == selectedCategoryName }) else {
                return .missingCategory
            }
        case .transfer:
            if transferMode == .internalTransfer {
                guard let destination = selectedToAccount else {
                    return .missingDestinationAccount
                }
                if destination.id == sourceAccount.id {
                    return .identicalTransferAccounts
                }
            }
        }

        return nil
    }

    var canSave: Bool {
        validationIssue == nil && !isSubmitting
    }

    func selectTransactionType(_ newType: TransactionType) {
        type = newType
    }

    func formatAmountFieldToTwoDecimals() {
        guard let amount = parsedAmount else { return }
        amountText = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
    }

    func buildTransaction() throws -> MobileTransaction {
        if let issue = validationIssue {
            throw issue
        }

        guard let amount = parsedAmount else {
            throw TransactionValidationError.invalidAmount
        }
        guard let sourceAccount = selectedAccount else {
            throw TransactionValidationError.missingAccount
        }

        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNotes = cleanNotes.isEmpty ? nil : cleanNotes
        let transactionId = UUID().uuidString.lowercased()
        let dateString = formattedDate

        switch type {
        case .debit, .credit:
            return MobileTransaction(
                id: transactionId,
                date: dateString,
                type: type,
                transferDirection: nil,
                amount: amount,
                merchant: cleanMerchant,
                accountId: sourceAccount.id,
                accountName: sourceAccount.name,
                categoryName: selectedCategoryName,
                toAccountId: nil,
                toAccountName: nil,
                notes: normalizedNotes
            )

        case .transfer:
            switch transferMode {
            case .internalTransfer:
                guard let destination = selectedToAccount else {
                    throw TransactionValidationError.missingDestinationAccount
                }
                return MobileTransaction(
                    id: transactionId,
                    date: dateString,
                    type: .transfer,
                    transferDirection: nil,
                    amount: amount,
                    merchant: cleanMerchant,
                    accountId: sourceAccount.id,
                    accountName: sourceAccount.name,
                    categoryName: nil,
                    toAccountId: destination.id,
                    toAccountName: destination.name,
                    notes: normalizedNotes
                )

            case .externalTransfer:
                return MobileTransaction(
                    id: transactionId,
                    date: dateString,
                    type: .transfer,
                    transferDirection: transferDirection.rawValue,
                    amount: amount,
                    merchant: cleanMerchant,
                    accountId: sourceAccount.id,
                    accountName: sourceAccount.name,
                    categoryName: nil,
                    toAccountId: nil,
                    toAccountName: nil,
                    notes: normalizedNotes
                )
            }
        }
    }

    func resetForm() {
        date = Date()
        amountText = ""
        merchant = ""
        notes = ""
        errorMessage = nil
        syncDefaultsForTransactionType()
        ensureDistinctDestinationAccount()
    }

    // MARK: - Private Helpers

    private func syncDefaultsForTransactionType() {
        switch type {
        case .debit, .credit:
            let validCategories = filteredCategories
            if !validCategories.contains(where: { $0.name == selectedCategoryName }) {
                selectedCategoryName = validCategories.first?.name ?? ""
            }
        case .transfer:
            ensureDistinctDestinationAccount()
        }
    }

    private func ensureDistinctDestinationAccount() {
        if selectedToAccountId == selectedAccountId || selectedToAccount == nil {
            selectedToAccountId = availableDestinationAccounts.first?.id ?? ""
        }
    }
}

import Foundation
import FoundationModels

// MARK: - Generable Schemas (iOS 26+ Apple On-Device Intelligence)

@available(iOS 26.0, *)
@Generable
nonisolated struct GenerableReceiptItem: Sendable {
    @Guide(description: "Concise item description from the receipt line")
    var name: String

    @Guide(description: "Line item price as a positive number")
    var price: Double

    @Guide(description: "Exact expense category name chosen from the provided catalog")
    var categoryName: String
}

@available(iOS 26.0, *)
@Generable
nonisolated struct GenerableReceiptPayload: Sendable {
    @Guide(description: "Store or merchant name")
    var merchant: String

    @Guide(description: "Receipt date in yyyy-MM-dd format, or empty string if not shown")
    var dateISO: String

    @Guide(description: "Last 4 digits of payment card if printed on receipt, or empty string")
    var cardLast4: String

    @Guide(description: "Total tax, tip, and fees on the receipt, or 0")
    var taxAndTip: Double

    @Guide(description: "Total discounts or coupons as a positive number, or 0")
    var discount: Double

    @Guide(description: "Final grand total charged on the receipt")
    var grandTotal: Double

    @Guide(description: "Individual purchased line items (excluding tax, subtotal, and total lines)")
    var items: [GenerableReceiptItem]
}

@available(iOS 26.0, *)
@Generable
nonisolated struct GenerableNLTransactionPayload: Sendable {
    @Guide(description: "One of: debit, credit, transfer")
    var transactionType: String

    @Guide(description: "For transfers only: internal or external; otherwise empty string")
    var transferMode: String

    @Guide(description: "For external transfers only: debit or credit; otherwise empty string")
    var transferDirection: String

    @Guide(description: "Positive transaction amount")
    var amount: Double

    @Guide(description: "Transaction date in yyyy-MM-dd format")
    var dateISO: String

    @Guide(description: "Merchant or description translated into clean English")
    var merchant: String

    @Guide(description: "Source account name or last 4 digits mentioned by user, or empty string")
    var sourceAccountHint: String

    @Guide(description: "Destination account name for internal transfer, or empty string")
    var destinationAccountHint: String

    @Guide(description: "Exact category name from catalog for debit/credit, or empty string")
    var categoryHint: String

    @Guide(description: "Optional context translated into clean English, or empty string")
    var notes: String

    @Guide(description: "One-sentence English summary of the parsed transaction")
    var englishSummary: String
}

// MARK: - On-Device AI Service

@MainActor
final class OnDeviceAIService {
    var isAppleIntelligenceAvailable: Bool {
        if #available(iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        return false
    }

    func analyzeReceipt(
        ocrText: String,
        catalog: MobileCatalog,
        referenceDate: Date = Date()
    ) async -> ParsedReceiptDraft {
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            do {
                return try await analyzeReceiptWithAppleIntelligence(
                    ocrText: ocrText,
                    catalog: catalog,
                    referenceDate: referenceDate
                )
            } catch {
                // Fall back gracefully if model generation hits context or guardrail limits.
            }
        }

        return FallbackFinanceParser.parseReceipt(
            ocrText: ocrText,
            catalog: catalog,
            referenceDate: referenceDate
        )
    }

    func parseNaturalLanguage(
        _ text: String,
        catalog: MobileCatalog,
        referenceDate: Date = Date()
    ) async -> NaturalLanguageTransactionDraft {
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            do {
                return try await parseNaturalLanguageWithAppleIntelligence(
                    text,
                    catalog: catalog,
                    referenceDate: referenceDate
                )
            } catch {
                // Fall back gracefully to deterministic parser.
            }
        }

        return FallbackFinanceParser.parseNaturalLanguage(
            text,
            catalog: catalog,
            referenceDate: referenceDate
        )
    }

    // MARK: - Apple Intelligence (FoundationModels)

    @available(iOS 26.0, *)
    private func analyzeReceiptWithAppleIntelligence(
        ocrText: String,
        catalog: MobileCatalog,
        referenceDate: Date
    ) async throws -> ParsedReceiptDraft {
        let categoryNames = catalog.expenseCategories.map(\.name).joined(separator: ", ")
        let accountDescriptions = catalog.accounts.map(\.displayLabel).joined(separator: "; ")
        let todayISO = TransactionDateFormatter.string(from: referenceDate)

        let session = LanguageModelSession(
            instructions: """
            You are an on-device personal finance receipt parser.
            Extract the merchant, date (default \(todayISO) if missing), card last 4 digits if present, tax/tip, discount, grand total, and purchased line items.
            Assign every line item's categoryName strictly from this list: [\(categoryNames)].
            Known user accounts: [\(accountDescriptions)].
            Translate non-English item names into concise English. Do not include subtotal, total, or tax rows in items.
            """
        )

        let response = try await session.respond(
            to: "Receipt OCR text:\n\(ocrText)",
            generating: GenerableReceiptPayload.self
        )
        let payload = response.content

        let parsedItems = payload.items
            .filter { $0.price > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { item in
                let matchedCat = CatalogMatchingHelper.matchCategory(
                    hint: item.categoryName,
                    itemText: item.name,
                    for: .debit,
                    in: catalog
                )
                return ParsedReceiptLineItem(
                    name: item.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    amount: (item.price * 100).rounded() / 100,
                    categoryName: matchedCat
                )
            }

        let resolvedDate = TransactionDateFormatter.date(from: payload.dateISO) ?? referenceDate
        let regexLast4 = CatalogMatchingHelper.extractCardLast4(from: ocrText)
        let cleanModelLast4 = payload.cardLast4.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLast4 = (cleanModelLast4.count == 4 ? cleanModelLast4 : nil) ?? regexLast4
        let matchedAccount = CatalogMatchingHelper.matchAccount(last4: resolvedLast4, hint: ocrText, in: catalog)

        let finalItems = parsedItems.isEmpty
            ? FallbackFinanceParser.parseReceipt(ocrText: ocrText, catalog: catalog, referenceDate: referenceDate).items
            : parsedItems

        let resolvedGrandTotal: Double = {
            if payload.grandTotal > 0 {
                return (payload.grandTotal * 100).rounded() / 100
            }
            let sum = finalItems.reduce(0.0) { $0 + $1.amount } + max(0, payload.taxAndTip) - max(0, payload.discount)
            return max(0, (sum * 100).rounded() / 100)
        }()

        return ParsedReceiptDraft(
            merchant: payload.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Scanned Merchant"
                : payload.merchant.trimmingCharacters(in: .whitespacesAndNewlines),
            date: resolvedDate,
            items: finalItems,
            taxAndFees: max(0, (payload.taxAndTip * 100).rounded() / 100),
            discount: max(0, (payload.discount * 100).rounded() / 100),
            grandTotal: resolvedGrandTotal,
            detectedCardLast4: resolvedLast4,
            selectedAccountId: matchedAccount?.id ?? catalog.accounts.first?.id ?? "",
            engineBadge: "Apple On-Device Intelligence",
            rawOCRText: ocrText
        )
    }

    @available(iOS 26.0, *)
    private func parseNaturalLanguageWithAppleIntelligence(
        _ text: String,
        catalog: MobileCatalog,
        referenceDate: Date
    ) async throws -> NaturalLanguageTransactionDraft {
        let expenseCats = catalog.expenseCategories.map(\.name).joined(separator: ", ")
        let incomeCats = catalog.incomeCategories.map(\.name).joined(separator: ", ")
        let accountList = catalog.accounts.map(\.displayLabel).joined(separator: "; ")
        let todayISO = TransactionDateFormatter.string(from: referenceDate)

        let session = LanguageModelSession(
            instructions: """
            You are an on-device personal finance assistant.
            Translate any non-English or mixed-language user input into clean English and structure it into a financial transaction.
            Today's date is \(todayISO). Resolve relative dates like "yesterday" into yyyy-MM-dd.
            Accounts: [\(accountList)].
            Expense categories (for debit): [\(expenseCats)].
            Income categories (for credit): [\(incomeCats)].
            Set transactionType to "debit", "credit", or "transfer".
            For transfers between two user accounts, set transferMode to "internal"; for external transfers, set transferMode to "external" and transferDirection to "debit" or "credit".
            """
        )

        let response = try await session.respond(
            to: text,
            generating: GenerableNLTransactionPayload.self
        )
        let payload = response.content

        let type = TransactionType(rawValue: payload.transactionType.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) ?? .debit
        let transferMode: TransferMode = payload.transferMode.lowercased().contains("external") ? .externalTransfer : .internalTransfer
        let transferDirection = TransferDirection(rawValue: payload.transferDirection.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) ?? .debit
        let resolvedDate = TransactionDateFormatter.date(from: payload.dateISO) ?? referenceDate

        let last4 = CatalogMatchingHelper.extractCardLast4(from: text)
        let sourceAccount = CatalogMatchingHelper.matchAccount(
            last4: last4,
            hint: payload.sourceAccountHint.isEmpty ? text : payload.sourceAccountHint,
            in: catalog
        )
        let destinationAccount = CatalogMatchingHelper.matchAccount(
            last4: nil,
            hint: payload.destinationAccountHint,
            in: catalog,
            excludingId: sourceAccount?.id
        )

        let matchedCategory = CatalogMatchingHelper.matchCategory(
            hint: payload.categoryHint,
            itemText: "\(payload.merchant) \(text)",
            for: type,
            in: catalog
        )

        let cleanMerchant = payload.merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        return NaturalLanguageTransactionDraft(
            type: type,
            amount: max(0, (payload.amount * 100).rounded() / 100),
            date: resolvedDate,
            merchant: cleanMerchant.isEmpty ? "Quick Transaction" : cleanMerchant,
            accountId: sourceAccount?.id ?? catalog.accounts.first?.id ?? "",
            categoryName: matchedCategory,
            transferMode: transferMode,
            toAccountId: destinationAccount?.id ?? "",
            transferDirection: transferDirection,
            notes: payload.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            englishSummary: payload.englishSummary.trimmingCharacters(in: .whitespacesAndNewlines),
            engineBadge: "Apple On-Device Intelligence"
        )
    }
}

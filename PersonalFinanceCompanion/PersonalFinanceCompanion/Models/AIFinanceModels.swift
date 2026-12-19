import Foundation

// MARK: - Receipt AI Models

struct ParsedReceiptLineItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var amount: Double
    var categoryName: String

    init(
        id: UUID = UUID(),
        name: String,
        amount: Double,
        categoryName: String
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.categoryName = categoryName
    }
}

enum ReceiptSaveMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case splitByCategory
    case singleTransaction

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .splitByCategory:
            return "Split by Category"
        case .singleTransaction:
            return "Merge into Single"
        }
    }
}

struct ParsedReceiptDraft: Equatable, Sendable {
    var merchant: String
    var date: Date
    var items: [ParsedReceiptLineItem]
    var taxAndFees: Double
    var discount: Double
    var grandTotal: Double
    var detectedCardLast4: String?
    var selectedAccountId: String
    var engineBadge: String
    var rawOCRText: String

    var itemsSubtotal: Double {
        let sum = items
            .filter { $0.amount > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .reduce(0.0) { $0 + $1.amount }
        return (sum * 100).rounded() / 100
    }

    var effectiveTotal: Double {
        if grandTotal > 0 {
            return (grandTotal * 100).rounded() / 100
        }
        let computed = max(0, itemsSubtotal + taxAndFees - discount)
        return (computed * 100).rounded() / 100
    }
}

struct ReceiptCategorySplitGroup: Identifiable, Equatable, Sendable {
    var id: String { categoryName }
    let categoryName: String
    let items: [ParsedReceiptLineItem]
    let itemsSubtotal: Double
    let allocatedAdjustments: Double
    let finalAmount: Double
}

// MARK: - Voice / Natural-Language Transaction Draft

struct NaturalLanguageTransactionDraft: Identifiable, Equatable, Sendable {
    let id: UUID
    var type: TransactionType
    var amount: Double
    var date: Date
    var merchant: String
    var accountId: String
    var categoryName: String
    var transferMode: TransferMode
    var toAccountId: String
    var transferDirection: TransferDirection
    var notes: String
    var englishSummary: String
    var engineBadge: String

    init(
        id: UUID = UUID(),
        type: TransactionType,
        amount: Double,
        date: Date,
        merchant: String,
        accountId: String,
        categoryName: String,
        transferMode: TransferMode = .internalTransfer,
        toAccountId: String = "",
        transferDirection: TransferDirection = .debit,
        notes: String = "",
        englishSummary: String = "",
        engineBadge: String = "On-Device AI"
    ) {
        self.id = id
        self.type = type
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.accountId = accountId
        self.categoryName = categoryName
        self.transferMode = transferMode
        self.toAccountId = toAccountId
        self.transferDirection = transferDirection
        self.notes = notes
        self.englishSummary = englishSummary
        self.engineBadge = engineBadge
    }

    func toPreviewTransaction(in catalog: MobileCatalog) -> MobileTransaction? {
        let roundedAmount = (amount * 100).rounded() / 100
        guard roundedAmount > 0 else { return nil }

        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else { return nil }

        guard let sourceAccount = catalog.accounts.first(where: { $0.id == accountId })
            ?? catalog.accounts.first else {
            return nil
        }

        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNotes = cleanNotes.isEmpty ? nil : cleanNotes
        let dateString = TransactionDateFormatter.string(from: date)
        let txId = UUID().uuidString.lowercased()

        switch type {
        case .debit, .credit:
            let validCategories = catalog.categories(for: type)
            let resolvedCategory = validCategories.first(where: { $0.name == categoryName })?.name
                ?? validCategories.first?.name
            return MobileTransaction(
                id: txId,
                date: dateString,
                type: type,
                transferDirection: nil,
                amount: roundedAmount,
                merchant: cleanMerchant,
                accountId: sourceAccount.id,
                accountName: sourceAccount.name,
                categoryName: resolvedCategory,
                toAccountId: nil,
                toAccountName: nil,
                notes: normalizedNotes
            )

        case .transfer:
            switch transferMode {
            case .internalTransfer:
                let destination = catalog.accounts.first(where: { $0.id == toAccountId && $0.id != sourceAccount.id })
                    ?? catalog.accounts.first(where: { $0.id != sourceAccount.id })
                guard let destination else { return nil }
                return MobileTransaction(
                    id: txId,
                    date: dateString,
                    type: .transfer,
                    transferDirection: nil,
                    amount: roundedAmount,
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
                    id: txId,
                    date: dateString,
                    type: .transfer,
                    transferDirection: transferDirection.rawValue,
                    amount: roundedAmount,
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

    func prettyJSON(in catalog: MobileCatalog) -> String {
        guard let transaction = toPreviewTransaction(in: catalog) else {
            return "{}"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(transaction),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}

// MARK: - Penny-Exact Split & Merge Calculator

enum ReceiptSplitCalculator {
    static func computeGroups(
        items: [ParsedReceiptLineItem],
        effectiveTotal: Double
    ) -> [ReceiptCategorySplitGroup] {
        let validItems = items.filter {
            $0.amount > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !validItems.isEmpty else { return [] }

        var groupedByCategory: [String: [ParsedReceiptLineItem]] = [:]
        for item in validItems {
            let key = item.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedKey = key.isEmpty ? "Uncategorized" : key
            groupedByCategory[normalizedKey, default: []].append(item)
        }

        struct RawGroup {
            let categoryName: String
            let items: [ParsedReceiptLineItem]
            let subtotal: Double
        }

        let sortedGroups = groupedByCategory.map { key, groupItems -> RawGroup in
            let sub = groupItems.reduce(0.0) { $0 + $1.amount }
            return RawGroup(categoryName: key, items: groupItems, subtotal: (sub * 100).rounded() / 100)
        }
        .sorted { lhs, rhs in
            if lhs.subtotal != rhs.subtotal {
                return lhs.subtotal > rhs.subtotal
            }
            return lhs.categoryName < rhs.categoryName
        }

        let targetTotalCents = max(0, Int((effectiveTotal * 100).rounded()))
        let allItemsSubtotal = sortedGroups.reduce(0.0) { $0 + $1.subtotal }

        var allocatedCents = Array(repeating: 0, count: sortedGroups.count)
        if allItemsSubtotal > 0 && targetTotalCents > 0 {
            var remainders: [(index: Int, fraction: Double)] = []
            var assignedSum = 0

            for (index, group) in sortedGroups.enumerated() {
                let exactCents = Double(targetTotalCents) * (group.subtotal / allItemsSubtotal)
                let base = Int(floor(exactCents))
                allocatedCents[index] = base
                assignedSum += base
                remainders.append((index: index, fraction: exactCents - Double(base)))
            }

            let remainingPennies = targetTotalCents - assignedSum
            if remainingPennies > 0 {
                let ordered = remainders.sorted { lhs, rhs in
                    if lhs.fraction != rhs.fraction {
                        return lhs.fraction > rhs.fraction
                    }
                    return lhs.index < rhs.index
                }
                for offset in 0..<min(remainingPennies, ordered.count) {
                    allocatedCents[ordered[offset].index] += 1
                }
            }
        }

        return sortedGroups.enumerated().map { index, group in
            let finalAmount = Double(allocatedCents[index]) / 100.0
            let adjustments = ((finalAmount - group.subtotal) * 100).rounded() / 100.0
            return ReceiptCategorySplitGroup(
                categoryName: group.categoryName,
                items: group.items,
                itemsSubtotal: group.subtotal,
                allocatedAdjustments: adjustments,
                finalAmount: finalAmount
            )
        }
    }

    static func buildTransactions(
        from draft: ParsedReceiptDraft,
        mode: ReceiptSaveMode,
        singleOverrideCategory: String?,
        catalog: MobileCatalog
    ) -> [MobileTransaction] {
        guard let account = catalog.accounts.first(where: { $0.id == draft.selectedAccountId })
            ?? catalog.accounts.first else {
            return []
        }

        let cleanMerchant = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchantName = cleanMerchant.isEmpty ? "Receipt Purchase" : cleanMerchant
        let dateString = TransactionDateFormatter.string(from: draft.date)
        let effectiveTotal = draft.effectiveTotal
        guard effectiveTotal > 0 else { return [] }

        let groups = computeGroups(items: draft.items, effectiveTotal: effectiveTotal)
        let symbol = catalog.currencySymbol
        let totalFormatted = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), effectiveTotal)

        if mode == .splitByCategory, groups.count > 1 {
            let validGroups = groups.filter { $0.finalAmount > 0 }
            return validGroups.enumerated().map { index, group in
                let itemSummary = group.items.prefix(4).map { item in
                    let p = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), item.amount)
                    return "\(item.name) \(symbol)\(p)"
                }.joined(separator: ", ")
                let extraSuffix = group.items.count > 4 ? " +\(group.items.count - 4) more" : ""
                let note = "Split \(index + 1)/\(validGroups.count) (bill \(symbol)\(totalFormatted)): \(itemSummary)\(extraSuffix)"

                return MobileTransaction(
                    id: UUID().uuidString.lowercased(),
                    date: dateString,
                    type: .debit,
                    transferDirection: nil,
                    amount: group.finalAmount,
                    merchant: merchantName,
                    accountId: account.id,
                    accountName: account.name,
                    categoryName: group.categoryName,
                    toAccountId: nil,
                    toAccountName: nil,
                    notes: note
                )
            }
        }

        // Single / merged transaction
        let resolvedCategory: String? = {
            if let override = singleOverrideCategory,
               catalog.expenseCategories.contains(where: { $0.name == override }) {
                return override
            }
            if let dominant = groups.first?.categoryName,
               catalog.expenseCategories.contains(where: { $0.name == dominant }) {
                return dominant
            }
            return catalog.expenseCategories.first?.name
        }()

        let allValidItems = draft.items.filter {
            $0.amount > 0 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let note: String? = {
            guard !allValidItems.isEmpty else { return nil }
            let preview = allValidItems.prefix(5).map { item in
                let p = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), item.amount)
                return "\(item.name) \(symbol)\(p)"
            }.joined(separator: ", ")
            let suffix = allValidItems.count > 5 ? " +\(allValidItems.count - 5) more" : ""
            return "Items: \(preview)\(suffix)"
        }()

        return [
            MobileTransaction(
                id: UUID().uuidString.lowercased(),
                date: dateString,
                type: .debit,
                transferDirection: nil,
                amount: effectiveTotal,
                merchant: merchantName,
                accountId: account.id,
                accountName: account.name,
                categoryName: resolvedCategory,
                toAccountId: nil,
                toAccountName: nil,
                notes: note
            )
        ]
    }
}

// MARK: - Fuzzy Catalog Matcher

enum CatalogMatchingHelper {
    static func extractCardLast4(from text: String) -> String? {
        let patterns = [
            #"(?:ending\s+in|card\s*(?:#|no\.?)?|visa|mastercard|amex|discover|debit|credit)[^\d]{0,12}(\d{4})\b"#,
            #"(?:\*{2,}|x{2,}|•{2,}|\.{2,})\s*(\d{4})\b"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if let match = regex.firstMatch(in: text, range: range),
                   match.numberOfRanges > 1,
                   let groupRange = Range(match.range(at: 1), in: text) {
                    return String(text[groupRange])
                }
            }
        }
        return nil
    }

    static func matchAccount(
        last4: String?,
        hint: String?,
        in catalog: MobileCatalog,
        excludingId: String? = nil
    ) -> CatalogAccount? {
        let candidates = catalog.accounts.filter { $0.id != excludingId }
        guard !candidates.isEmpty else { return nil }

        if let last4 {
            let trimmed4 = last4.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed4.count == 4,
               let byLast4 = candidates.first(where: { $0.name.contains(trimmed4) }) {
                return byLast4
            }
        }

        if let hint {
            let normalizedHint = hint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !normalizedHint.isEmpty {
                let tokens = normalizedHint
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { $0.count >= 2 }

                var bestAccount: CatalogAccount?
                var bestScore = 0

                for account in candidates {
                    let haystack = "\(account.name) \(account.institution ?? "") \(account.type)".lowercased()
                    var score = 0
                    if haystack.contains(normalizedHint) {
                        score += 10
                    }
                    for token in tokens where haystack.contains(token) {
                        score += 2
                    }
                    if score > bestScore {
                        bestScore = score
                        bestAccount = account
                    }
                }

                if bestScore > 0, let bestAccount {
                    return bestAccount
                }
            }
        }

        return candidates.first
    }

    static func matchCategory(
        hint: String?,
        itemText: String = "",
        for type: TransactionType,
        in catalog: MobileCatalog
    ) -> String {
        let categories = catalog.categories(for: type)
        guard !categories.isEmpty else { return "" }

        let cleanHint = (hint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanHint.isEmpty {
            if let exact = categories.first(where: { $0.name.caseInsensitiveCompare(cleanHint) == .orderedSame }) {
                return exact.name
            }
            if let partial = categories.first(where: {
                $0.name.localizedCaseInsensitiveContains(cleanHint) ||
                cleanHint.localizedCaseInsensitiveContains($0.name)
            }) {
                return partial.name
            }
        }

        let combined = "\(cleanHint) \(itemText)".lowercased()
        let keywordBuckets: [(keywords: [String], categoryHints: [String])] = [
            (["grocery", "groceries", "milk", "egg", "bread", "produce", "apple", "banana", "cheese", "chicken", "meat", "vegetable", "supermarket", "whole foods", "trader joe", "walmart", "costco", "food"], ["grocer", "food", "supermarket"]),
            (["coffee", "latte", "cafe", "starbucks", "restaurant", "dinner", "lunch", "breakfast", "pizza", "burger", "chipotle", "dining"], ["dining", "restaurant", "coffee", "food", "grocer"]),
            (["uber", "lyft", "gas", "fuel", "shell", "chevron", "parking", "transit", "flight", "airline", "train"], ["transport", "travel", "auto", "gas"]),
            (["detergent", "towel", "soap", "shampoo", "household", "cleaning", "home", "hardware"], ["household", "home", "shopping", "grocer"]),
            (["salary", "paycheck", "payroll", "wages", "bonus", "deposit", "refund", "reimbursement", "client", "freelance"], ["paycheck", "salary", "income", "refund"])
        ]

        for bucket in keywordBuckets {
            if bucket.keywords.contains(where: { combined.contains($0) }) {
                for catHint in bucket.categoryHints {
                    if let matched = categories.first(where: { $0.name.lowercased().contains(catHint) }) {
                        return matched.name
                    }
                }
            }
        }

        return categories.first?.name ?? ""
    }
}

// MARK: - Deterministic Fallback Parser (Used When Apple Intelligence Is Unavailable)

enum FallbackFinanceParser {
    static func parseReceipt(
        ocrText: String,
        catalog: MobileCatalog,
        referenceDate: Date = Date()
    ) -> ParsedReceiptDraft {
        let lines = ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let merchant = lines.first(where: { line in
            let lower = line.lowercased()
            return !lower.contains("receipt") && !lower.contains("invoice") && line.rangeOfCharacter(from: .letters) != nil
        }) ?? "Scanned Merchant"

        var parsedDate = referenceDate
        if let dateMatch = firstMatch(pattern: #"\b(20\d{2}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]20\d{2})\b"#, in: ocrText) {
            let formats = ["yyyy-MM-dd", "yyyy/MM/dd", "MM/dd/yyyy", "M/d/yyyy", "MM-dd-yyyy"]
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            for format in formats {
                df.dateFormat = format
                if let candidate = df.date(from: dateMatch) {
                    parsedDate = candidate
                    break
                }
            }
        }

        var items: [ParsedReceiptLineItem] = []
        var taxAndFees: Double = 0
        var discount: Double = 0
        var grandTotal: Double = 0

        let priceLineRegex = try? NSRegularExpression(pattern: #"^(.*?)\s+[-]?\$?\s*(\d{1,5}(?:[.,]\d{2}))\s*[A-Z]?$"#)
        for line in lines.dropFirst() {
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = priceLineRegex?.firstMatch(in: line, range: nsRange),
                  match.numberOfRanges >= 3,
                  let nameRange = Range(match.range(at: 1), in: line),
                  let amountRange = Range(match.range(at: 2), in: line) else {
                continue
            }

            let rawName = String(line[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedAmountStr = String(line[amountRange]).replacingOccurrences(of: ",", with: ".")
            guard let value = Double(normalizedAmountStr), value > 0 else { continue }

            let lower = rawName.lowercased()
            if lower.contains("grand total") || lower == "total" || lower.hasPrefix("total ") || lower.contains("amount due") || lower.contains("balance due") {
                grandTotal = max(grandTotal, value)
            } else if lower.contains("subtotal") || lower.contains("sub-total") || lower.contains("change") || lower.contains("cash") || lower.contains("visa") || lower.contains("mastercard") {
                continue
            } else if lower.contains("tax") || lower.contains("tip") || lower.contains("fee") {
                taxAndFees += value
            } else if lower.contains("discount") || lower.contains("coupon") || lower.contains("savings") {
                discount += value
            } else if !rawName.isEmpty {
                let category = CatalogMatchingHelper.matchCategory(
                    hint: nil,
                    itemText: rawName,
                    for: .debit,
                    in: catalog
                )
                items.append(ParsedReceiptLineItem(name: rawName, amount: value, categoryName: category))
            }
        }

        if items.isEmpty && grandTotal > 0 {
            let fallbackCat = catalog.expenseCategories.first?.name ?? ""
            items.append(ParsedReceiptLineItem(name: merchant, amount: grandTotal, categoryName: fallbackCat))
        }

        if grandTotal <= 0 {
            let sum = items.reduce(0.0) { $0 + $1.amount } + taxAndFees - discount
            grandTotal = max(0, (sum * 100).rounded() / 100)
        }

        let last4 = CatalogMatchingHelper.extractCardLast4(from: ocrText)
        let matchedAccount = CatalogMatchingHelper.matchAccount(last4: last4, hint: ocrText, in: catalog)

        return ParsedReceiptDraft(
            merchant: merchant,
            date: parsedDate,
            items: items,
            taxAndFees: (taxAndFees * 100).rounded() / 100,
            discount: (discount * 100).rounded() / 100,
            grandTotal: (grandTotal * 100).rounded() / 100,
            detectedCardLast4: last4,
            selectedAccountId: matchedAccount?.id ?? catalog.accounts.first?.id ?? "",
            engineBadge: "On-Device Smart Parser",
            rawOCRText: ocrText
        )
    }

    static func parseNaturalLanguage(
        _ input: String,
        catalog: MobileCatalog,
        referenceDate: Date = Date()
    ) -> NaturalLanguageTransactionDraft {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        // Detect amount
        let amount: Double = {
            if let numStr = firstMatch(pattern: #"\$?\s*(\d{1,6}(?:[.,]\d{1,2})?)"#, in: trimmed) {
                let normalized = numStr
                    .replacingOccurrences(of: "$", with: "")
                    .replacingOccurrences(of: ",", with: ".")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let val = Double(normalized), val > 0 {
                    return (val * 100).rounded() / 100
                }
            }
            return 0
        }()

        // Detect date relative keywords
        let date: Date = {
            if lower.contains("yesterday") {
                return Calendar.current.date(byAdding: .day, value: -1, to: referenceDate) ?? referenceDate
            }
            return referenceDate
        }()

        // Detect transaction type
        let isTransfer = lower.contains("transfer") || lower.contains("moved") || lower.contains("move ") || lower.contains("send ") || lower.contains("payment to")
        let isIncome = !isTransfer && (
            lower.contains("received") || lower.contains("refund") || lower.contains("paycheck") ||
            lower.contains("salary") || lower.contains("deposited") || lower.contains("earned") || lower.contains("income")
        )
        let type: TransactionType = isTransfer ? .transfer : (isIncome ? .credit : .debit)

        let last4 = CatalogMatchingHelper.extractCardLast4(from: trimmed)

        // Attempt transfer from -> to parsing
        var sourceAccount = CatalogMatchingHelper.matchAccount(last4: last4, hint: trimmed, in: catalog)
        var toAccount: CatalogAccount?
        var transferMode: TransferMode = .externalTransfer

        if type == .transfer {
            if let fromTo = extractFromTo(in: trimmed) {
                sourceAccount = CatalogMatchingHelper.matchAccount(last4: last4, hint: fromTo.from, in: catalog)
                if let matchedDest = CatalogMatchingHelper.matchAccount(
                    last4: nil,
                    hint: fromTo.to,
                    in: catalog,
                    excludingId: sourceAccount?.id
                ), fromTo.to.lowercased().contains("external") == false {
                    // Check if destination hint actually matched a keyword in catalog account
                    let destHaystack = "\(matchedDest.name) \(matchedDest.institution ?? "")".lowercased()
                    let toTokens = fromTo.to.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 }
                    if toTokens.contains(where: { destHaystack.contains($0) }) {
                        toAccount = matchedDest
                        transferMode = .internalTransfer
                    }
                }
            } else if catalog.accounts.count >= 2, !lower.contains("external") {
                transferMode = .internalTransfer
                toAccount = catalog.accounts.first(where: { $0.id != sourceAccount?.id })
            }
        }

        let transferDirection: TransferDirection = (lower.contains("incoming") || lower.contains("from external")) ? .credit : .debit

        // Extract merchant heuristic
        let merchant: String = {
            if let atMatch = firstMatch(pattern: #"(?:at|from|to)\s+([A-Za-z0-9&'.\- ]{2,32}?)(?:\s+(?:on|with|using|for|from)\b|$)"#, in: trimmed) {
                let cleaned = atMatch.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    return cleaned.capitalized
                }
            }
            if type == .transfer {
                return toAccount != nil ? "Internal Transfer" : "External Transfer"
            }
            return isIncome ? "Income Deposit" : "Quick Expense"
        }()

        let categoryName = CatalogMatchingHelper.matchCategory(
            hint: trimmed,
            itemText: trimmed,
            for: type,
            in: catalog
        )

        return NaturalLanguageTransactionDraft(
            type: type,
            amount: amount,
            date: date,
            merchant: merchant,
            accountId: sourceAccount?.id ?? catalog.accounts.first?.id ?? "",
            categoryName: categoryName,
            transferMode: transferMode,
            toAccountId: toAccount?.id ?? "",
            transferDirection: transferDirection,
            notes: trimmed,
            englishSummary: trimmed,
            engineBadge: "On-Device Smart Parser"
        )
    }

    private static func extractFromTo(in text: String) -> (from: String, to: String)? {
        let pattern = #"from\s+(.+?)\s+to\s+(.+?)(?:\s+(?:for|on|today|yesterday)\b|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 3,
              let fromRange = Range(match.range(at: 1), in: text),
              let toRange = Range(match.range(at: 2), in: text) else {
            return nil
        }
        return (String(text[fromRange]), String(text[toRange]))
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range) else {
            return nil
        }
        let targetRange = match.numberOfRanges > 1 ? match.range(at: 1) : match.range(at: 0)
        guard let swiftRange = Range(targetRange, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }
}

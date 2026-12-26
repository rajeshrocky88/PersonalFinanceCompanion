import SwiftUI

struct AddTransactionView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var formViewModel: AddTransactionViewModel
    @State private var saveSuccessCounter: Int = 0
    @FocusState private var focusedField: Field?

    private let profile: FinanceProfile
    private let onSave: @MainActor (MobileTransaction) async throws -> Void

    private enum Field: Hashable {
        case amount
        case merchant
        case notes
    }

    init(
        catalog: MobileCatalog,
        profile: FinanceProfile = .defaultPrimary,
        initialDraft: NaturalLanguageTransactionDraft? = nil,
        onSave: @escaping @MainActor (MobileTransaction) async throws -> Void
    ) {
        _formViewModel = State(initialValue: AddTransactionViewModel(catalog: catalog, initialDraft: initialDraft))
        self.profile = profile
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                profileGuardrailSection
                transactionTypeSection
                commonDetailsSection
                conditionalDetailsSection
                notesSection

                if let validationIssue = formViewModel.validationIssue,
                   !formViewModel.amountText.isEmpty || !formViewModel.merchant.isEmpty {
                    Section {
                        Label(validationIssue.localizedDescription, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(formViewModel.isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submitTransaction() }
                    } label: {
                        if formViewModel.isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!formViewModel.canSave)
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        if focusedField == .amount {
                            formViewModel.formatAmountFieldToTwoDecimals()
                        }
                        focusedField = nil
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                saveBottomButton
            }
            .sensoryFeedback(.success, trigger: saveSuccessCounter)
            .alert(
                "Unable to Save Transaction",
                isPresented: Binding(
                    get: { formViewModel.errorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            formViewModel.errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    formViewModel.errorMessage = nil
                }
            } message: {
                Text(formViewModel.errorMessage ?? "")
            }
        }
    }

    // MARK: - Form Sections

    private var profileGuardrailSection: some View {
        Section {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color(hex: profile.displayColorHex))
                    .frame(width: 10, height: 10)

                Text("Logging in \(profile.name) (\(formViewModel.currencySymbol) \(formViewModel.catalog.currency.uppercased()))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()
            }
            .listRowBackground(Color(hex: profile.displayColorHex).opacity(0.10))
        }
    }

    private var transactionTypeSection: some View {
        Section {
            Picker("Transaction Type", selection: $formViewModel.type) {
                ForEach(TransactionType.allCases) { transactionType in
                    Text(transactionType.displayTitle)
                        .tag(transactionType)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        } header: {
            Text("Type")
        }
    }

    private var commonDetailsSection: some View {
        Section {
            HStack {
                Text(formViewModel.currencySymbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)

                TextField("0.00", text: $formViewModel.amountText)
                    .keyboardType(.decimalPad)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .focused($focusedField, equals: .amount)
                    .onChange(of: focusedField) { oldValue, newValue in
                        if oldValue == .amount && newValue != .amount {
                            formViewModel.formatAmountFieldToTwoDecimals()
                        }
                    }
            }

            TextField("Merchant or Description", text: $formViewModel.merchant)
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .merchant)
                .submitLabel(.next)
                .onSubmit {
                    focusedField = .notes
                }

            DatePicker(
                "Date",
                selection: $formViewModel.date,
                displayedComponents: [.date]
            )

            Picker("Account", selection: $formViewModel.selectedAccountId) {
                ForEach(formViewModel.catalog.accounts) { account in
                    Text(account.displayLabel)
                        .tag(account.id)
                }
            }
        } header: {
            Text("Transaction Details")
        } footer: {
            if let amount = formViewModel.parsedAmount {
                Text("\(formViewModel.catalog.formatAmount(amount)) • Recorded as \(formViewModel.formattedDate)")
            } else {
                Text("Recorded as \(formViewModel.formattedDate) in \(formViewModel.catalog.currency.uppercased()).")
            }
        }
    }

    @ViewBuilder
    private var conditionalDetailsSection: some View {
        switch formViewModel.type {
        case .debit:
            categorySection(title: "Expense Category")
        case .credit:
            categorySection(title: "Income Category")
        case .transfer:
            transferSection
        }
    }

    private func categorySection(title: String) -> some View {
        Section(title) {
            if formViewModel.filteredCategories.isEmpty {
                Text("No matching categories found in mobile_catalog.json.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Category", selection: $formViewModel.selectedCategoryName) {
                    ForEach(formViewModel.filteredCategories) { category in
                        HStack(spacing: 10) {
                            CategoryColorBadge(category: category, size: 22)
                            Text(category.name)
                        }
                        .tag(category.name)
                    }
                }
                .pickerStyle(.navigationLink)

                if let selected = formViewModel.selectedCategory {
                    HStack(spacing: 10) {
                        CategoryColorBadge(category: selected, size: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selected.name)
                                .font(.subheadline.weight(.medium))
                            if let group = selected.budgetGroup {
                                Text(group.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var transferSection: some View {
        Section("Transfer Details") {
            Picker("Transfer Mode", selection: $formViewModel.transferMode) {
                ForEach(TransferMode.allCases) { mode in
                    Text(mode.displayTitle)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if formViewModel.transferMode == .internalTransfer {
                if formViewModel.availableDestinationAccounts.isEmpty {
                    Text("At least two accounts are required for an internal transfer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("To Account", selection: $formViewModel.selectedToAccountId) {
                        ForEach(formViewModel.availableDestinationAccounts) { account in
                            Text(account.displayLabel)
                                .tag(account.id)
                        }
                    }
                }
            } else {
                Picker("Transfer Direction", selection: $formViewModel.transferDirection) {
                    ForEach(TransferDirection.allCases) { direction in
                        Text(direction.displayTitle)
                            .tag(direction)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var notesSection: some View {
        Section("Notes (Optional)") {
            TextField("Add context (e.g., December statement payment)", text: $formViewModel.notes, axis: .vertical)
                .lineLimit(2...4)
                .focused($focusedField, equals: .notes)
        }
    }

    private var saveBottomButton: some View {
        Button {
            Task { await submitTransaction() }
        } label: {
            HStack(spacing: 10) {
                if formViewModel.isSubmitting {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: "icloud.and.arrow.up.fill")
                }
                Text(formViewModel.isSubmitting ? "Saving to Google Drive..." : "Save Transaction")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                formViewModel.canSave ? FinanceTheme.emeraldAccent : Color.gray.opacity(0.35),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .foregroundStyle(.white)
        }
        .disabled(!formViewModel.canSave)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: - Submission

    private func submitTransaction() async {
        focusedField = nil
        formViewModel.formatAmountFieldToTwoDecimals()

        do {
            let transaction = try formViewModel.buildTransaction()
            formViewModel.isSubmitting = true
            defer { formViewModel.isSubmitting = false }

            try await onSave(transaction)
            saveSuccessCounter += 1
            formViewModel.resetForm()
            dismiss()
        } catch {
            formViewModel.errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    AddTransactionView(catalog: .sample) { _ in }
}

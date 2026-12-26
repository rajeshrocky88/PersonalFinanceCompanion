import PhotosUI
import SwiftUI
import VisionKit

struct ReceiptScannerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let catalog: MobileCatalog
    var profile: FinanceProfile = .defaultPrimary
    let onSaveTransactions: @MainActor ([MobileTransaction]) async throws -> Void

    @State private var aiService = OnDeviceAIService()
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isPresentingCamera = false

    @State private var isProcessing = false
    @State private var processingMessage = "Running on-device OCR & AI..."
    @State private var draft: ParsedReceiptDraft?
    @State private var saveMode: ReceiptSaveMode = .splitByCategory
    @State private var singleOverrideCategory: String = ""
    @State private var showJSONPreview = false

    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    reviewForm(draft: draft)
                } else {
                    captureLandingView
                }
            }
            .navigationTitle("Scan Bill / Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }

                if draft != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Rescan") {
                            draft = nil
                            selectedPhotoItem = nil
                        }
                        .disabled(isSubmitting)
                    }
                }
            }
            .sheet(isPresented: $isPresentingCamera) {
                DocumentScannerView { images in
                    Task { await processCapturedImages(images) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadAndProcessPhoto(newItem) }
            }
            .alert(
                "Receipt Scanner",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Capture Landing

    private var captureLandingView: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(FinanceTheme.emeraldAccent.opacity(0.14))
                        .frame(width: 92, height: 92)
                    Image(systemName: "doc.viewfinder.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(FinanceTheme.emeraldAccent)
                }
                .padding(.top, 20)

                VStack(spacing: 8) {
                    Text("On-Device Receipt AI")
                        .font(.title2.weight(.bold))

                    Text("Capture a receipt photo. Apple Vision OCR + on-device AI will extract items, match categories, and detect your payment card.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if isProcessing {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(processingMessage)
                            .font(.subheadline.weight(.medium))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    VStack(spacing: 12) {
                        if VNDocumentCameraViewController.isSupported {
                            Button {
                                isPresentingCamera = true
                            } label: {
                                Label("Scan Receipt with Camera", systemImage: "camera.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 54)
                                    .background(FinanceTheme.emeraldAccent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .foregroundStyle(.white)
                            }
                        }

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("Choose Receipt Photo", systemImage: "photo.on.rectangle.angled")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(FinanceTheme.skyAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(FinanceTheme.skyAccent)
                        }

                        Button {
                            Task { await loadSampleReceipt() }
                        } label: {
                            Label("Try Sample Grocery & Home Bill", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Review & Split/Merge Form

    @ViewBuilder
    private func reviewForm(draft: ParsedReceiptDraft) -> some View {
        let draftBinding = Binding(
            get: { self.draft ?? draft },
            set: { self.draft = $0 }
        )
        let generatedTransactions = ReceiptSplitCalculator.buildTransactions(
            from: draft,
            mode: saveMode,
            singleOverrideCategory: singleOverrideCategory,
            catalog: catalog
        )
        let groups = ReceiptSplitCalculator.computeGroups(
            items: draft.items,
            effectiveTotal: draft.effectiveTotal
        )

        Form {
            Section {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: profile.displayColorHex))
                        .frame(width: 9, height: 9)
                    Text("Logging in \(profile.name) (\(catalog.currencySymbol) \(catalog.currency.uppercased()))")
                        .font(.caption.weight(.semibold))
                    Spacer()
                }
                .listRowBackground(Color(hex: profile.displayColorHex).opacity(0.10))

                HStack {
                    Label(draft.engineBadge, systemImage: "cpu.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FinanceTheme.emeraldAccent)
                    Spacer()
                    if let last4 = draft.detectedCardLast4 {
                        Text("Card •••• \(last4)")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(FinanceTheme.skyAccent.opacity(0.14), in: Capsule())
                            .foregroundStyle(FinanceTheme.skyAccent)
                    }
                }
            }

            Section("Merchant & Payment") {
                TextField("Merchant", text: draftBinding.merchant)
                    .textInputAutocapitalization(.words)

                DatePicker("Date", selection: draftBinding.date, displayedComponents: [.date])

                Picker("Account", selection: draftBinding.selectedAccountId) {
                    ForEach(catalog.accounts) { account in
                        Text(account.displayLabel).tag(account.id)
                    }
                }

                HStack {
                    Text("Receipt Total")
                    Spacer()
                    Text(catalog.currencySymbol)
                        .foregroundStyle(.secondary)
                    TextField("0.00", value: draftBinding.grandTotal, format: .number.precision(.fractionLength(2)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                }
            }

            Section("Drive Save Mode") {
                Picker("Save Mode", selection: $saveMode) {
                    ForEach(ReceiptSaveMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if saveMode == .splitByCategory && groups.count > 1 {
                    ForEach(groups) { group in
                        HStack {
                            if let cat = catalog.expenseCategories.first(where: { $0.name == group.categoryName }) {
                                CategoryColorBadge(category: cat, size: 22)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.categoryName)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(group.items.count) item(s) • tax/adj \(formatCurrency(group.allocatedAdjustments))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(formatCurrency(group.finalAmount))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                        }
                    }
                } else if !catalog.expenseCategories.isEmpty {
                    Picker("Merged Category", selection: $singleOverrideCategory) {
                        ForEach(catalog.expenseCategories) { category in
                            HStack(spacing: 8) {
                                CategoryColorBadge(category: category, size: 20)
                                Text(category.name)
                            }
                            .tag(category.name)
                        }
                    }
                }
            }

            Section {
                ForEach(draftBinding.items) { $item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField("Item", text: $item.name)
                                .font(.subheadline.weight(.medium))
                            Text(catalog.currencySymbol)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            TextField("0.00", value: $item.amount, format: .number.precision(.fractionLength(2)))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 78)
                        }

                        if !catalog.expenseCategories.isEmpty {
                            Picker("Category", selection: $item.categoryName) {
                                ForEach(catalog.expenseCategories) { category in
                                    Text(category.name).tag(category.name)
                                }
                            }
                            .pickerStyle(.menu)
                            .font(.caption)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onDelete { offsets in
                    draftBinding.wrappedValue.items.remove(atOffsets: offsets)
                }

                Button {
                    let defaultCat = catalog.expenseCategories.first?.name ?? ""
                    draftBinding.wrappedValue.items.append(
                        ParsedReceiptLineItem(name: "New Item", amount: 0.0, categoryName: defaultCat)
                    )
                } label: {
                    Label("Add Line Item", systemImage: "plus.circle")
                }
            } header: {
                Text("Extracted Items (\(draft.items.count))")
            }

            Section {
                DisclosureGroup("Preview Generated JSON (\(generatedTransactions.count) tx)", isExpanded: $showJSONPreview) {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(prettyJSON(for: generatedTransactions))
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.vertical, 6)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button {
                Task { await save(transactions: generatedTransactions) }
            } label: {
                HStack(spacing: 10) {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "icloud.and.arrow.up.fill")
                    }
                    Text(isSubmitting
                         ? "Saving to Drive..."
                         : "Save \(generatedTransactions.count) Transaction\(generatedTransactions.count == 1 ? "" : "s") to Drive")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    generatedTransactions.isEmpty ? Color.gray.opacity(0.35) : FinanceTheme.emeraldAccent,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .foregroundStyle(.white)
            }
            .disabled(generatedTransactions.isEmpty || isSubmitting)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    // MARK: - Actions

    private func loadAndProcessPhoto(_ item: PhotosPickerItem) async {
        isProcessing = true
        processingMessage = "Loading receipt photo..."
        defer { isProcessing = false }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                throw ReceiptOCRError.invalidImage
            }
            await processCapturedImages([image])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func processCapturedImages(_ images: [UIImage]) async {
        guard !images.isEmpty else { return }
        isProcessing = true
        processingMessage = "Extracting text & categorizing items on-device..."
        defer { isProcessing = false }

        do {
            let ocrText = try await ReceiptOCRService.recognizeText(from: images)
            let parsed = await aiService.analyzeReceipt(ocrText: ocrText, catalog: catalog)
            applyParsedDraft(parsed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadSampleReceipt() async {
        isProcessing = true
        processingMessage = "Analyzing sample bill with on-device AI..."
        defer { isProcessing = false }

        let sampleReceiptText = """
        WHOLE FOODS MARKET
        2026-12-18
        Organic Milk 1 Gal   5.49
        Free Range Eggs      4.99
        Fresh Avocados       6.50
        Laundry Detergent   14.99
        Tax                  2.56
        Total               34.53
        VISA **** 6922
        """
        let parsed = await aiService.analyzeReceipt(ocrText: sampleReceiptText, catalog: catalog)
        applyParsedDraft(parsed)
    }

    private func applyParsedDraft(_ parsed: ParsedReceiptDraft) {
        draft = parsed
        let groups = ReceiptSplitCalculator.computeGroups(items: parsed.items, effectiveTotal: parsed.effectiveTotal)
        singleOverrideCategory = groups.first?.categoryName ?? catalog.expenseCategories.first?.name ?? ""
    }

    private func save(transactions: [MobileTransaction]) async {
        guard !transactions.isEmpty else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            try await onSaveTransactions(transactions)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func formatCurrency(_ amount: Double) -> String {
        catalog.formatAmount(amount)
    }

    private func prettyJSON(for transactions: [MobileTransaction]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(MobileTransactionsInbox(transactions: transactions)),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}

#Preview {
    ReceiptScannerSheet(catalog: .sample) { _ in }
}

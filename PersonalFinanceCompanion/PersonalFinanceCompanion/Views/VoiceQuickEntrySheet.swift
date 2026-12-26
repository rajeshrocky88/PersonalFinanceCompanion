import SwiftUI

struct VoiceQuickEntrySheet: View {
    @Environment(\.dismiss) private var dismiss

    let catalog: MobileCatalog
    var profile: FinanceProfile = .defaultPrimary
    let onSaveTransaction: @MainActor (MobileTransaction) async throws -> Void
    let onEditInForm: @MainActor (NaturalLanguageTransactionDraft) -> Void

    @State private var speechService = SpeechTranscriberService()
    @State private var aiService = OnDeviceAIService()

    @State private var inputText: String = ""
    @State private var parsedDraft: NaturalLanguageTransactionDraft?
    @State private var isAnalyzing = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color(hex: profile.displayColorHex))
                            .frame(width: 9, height: 9)
                        Text("Logging in \(profile.name) (\(catalog.currencySymbol) \(catalog.currency.uppercased()))")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(hex: profile.displayColorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    voiceInputCard
                    exampleChipsSection

                    if let draft = parsedDraft {
                        parsedPreviewCard(draft: draft)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Voice & AI Quick Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        speechService.stopRecording()
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
            }
            .onChange(of: speechService.transcript) { _, newTranscript in
                if !newTranscript.isEmpty {
                    inputText = newTranscript
                }
            }
            .onChange(of: speechService.errorMessage) { _, newError in
                if let newError {
                    errorMessage = newError
                }
            }
            .onDisappear {
                speechService.stopRecording()
            }
            .alert(
                "Voice & AI Entry",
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

    // MARK: - Input Card

    private var voiceInputCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(
                    aiService.isAppleIntelligenceAvailable ? "Apple On-Device Intelligence" : "On-Device Smart Parser",
                    systemImage: "sparkles"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(FinanceTheme.emeraldAccent)

                Spacer()

                if speechService.isRecording {
                    Label("Listening", systemImage: "waveform")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }

            TextField(
                "Speak or type naturally (any language)...\ne.g. \"Spent 45.50 at Whole Foods on Sapphire card\"",
                text: $inputText,
                axis: .vertical
            )
            .lineLimit(3...6)
            .padding(12)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 12) {
                Button {
                    Task { await speechService.toggleRecording() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                        Text(speechService.isRecording ? "Stop" : "Speak")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        speechService.isRecording ? Color.red.opacity(0.15) : FinanceTheme.skyAccent.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .foregroundStyle(speechService.isRecording ? .red : FinanceTheme.skyAccent)
                }

                Button {
                    Task { await analyzeInput() }
                } label: {
                    HStack(spacing: 8) {
                        if isAnalyzing {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(isAnalyzing ? "Translating..." : "Build JSON")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Color.gray.opacity(0.35)
                            : FinanceTheme.emeraldAccent,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .foregroundStyle(.white)
                }
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzing)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var exampleChipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Try an Example")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    exampleChip("Paid 45.50 at Whole Foods with Sapphire 6922")
                    exampleChip("Received 1500 paycheck into Free Checking")
                    exampleChip("Transferred 250 from Checking to Credit Card")
                }
            }
        }
    }

    private func exampleChip(_ text: String) -> some View {
        Button {
            inputText = text
            Task { await analyzeInput() }
        } label: {
            Text(text)
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground), in: Capsule())
                .foregroundStyle(.primary)
        }
    }

    // MARK: - Parsed Preview & JSON Card

    private func parsedPreviewCard(draft: NaturalLanguageTransactionDraft) -> some View {
        let previewTx = draft.toPreviewTransaction(in: catalog)
        let jsonPreview = draft.prettyJSON(in: catalog)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Translated Transaction")
                    .font(.headline)
                Spacer()
                Text(draft.type.displayTitle)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(FinanceTheme.emeraldAccent.opacity(0.15), in: Capsule())
                    .foregroundStyle(FinanceTheme.emeraldAccent)
            }

            if !draft.englishSummary.isEmpty {
                Text(draft.englishSummary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 8) {
                summaryRow("Merchant", draft.merchant)
                summaryRow("Amount", catalog.formatAmount(draft.amount))
                summaryRow("Date", TransactionDateFormatter.string(from: draft.date))
                if let account = catalog.accounts.first(where: { $0.id == draft.accountId }) {
                    summaryRow("Account", account.displayLabel)
                }
                if draft.type == .transfer {
                    if draft.transferMode == .internalTransfer,
                       let dest = catalog.accounts.first(where: { $0.id == draft.toAccountId }) {
                        summaryRow("To Account", dest.displayLabel)
                    } else {
                        summaryRow("Direction", draft.transferDirection.displayTitle)
                    }
                } else if !draft.categoryName.isEmpty {
                    summaryRow("Category", draft.categoryName)
                }
            }
            .padding(12)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text("Generated JSON")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: true) {
                    Text(jsonPreview)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 12) {
                Button {
                    speechService.stopRecording()
                    dismiss()
                    onEditInForm(draft)
                } label: {
                    Text("Edit in Form")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.primary)
                }

                Button {
                    guard let previewTx else { return }
                    Task { await saveDirect(previewTx) }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "icloud.and.arrow.up.fill")
                        }
                        Text("Save to Drive")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        previewTx == nil ? Color.gray.opacity(0.35) : FinanceTheme.emeraldAccent,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .foregroundStyle(.white)
                }
                .disabled(previewTx == nil || isSubmitting)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func summaryRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Actions

    private func analyzeInput() async {
        speechService.stopRecording()
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isAnalyzing = true
        defer { isAnalyzing = false }

        parsedDraft = await aiService.parseNaturalLanguage(trimmed, catalog: catalog)
    }

    private func saveDirect(_ transaction: MobileTransaction) async {
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            try await onSaveTransaction(transaction)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    VoiceQuickEntrySheet(
        catalog: .sample,
        onSaveTransaction: { _ in },
        onEditInForm: { _ in }
    )
}

import SwiftUI

struct HomeView: View {
    @Bindable var viewModel: AppViewModel
    @State private var isConfirmingSignOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    greetingHeader

                    if let catalog = viewModel.catalog {
                        syncStatusCard(catalog: catalog)
                        aiCaptureSection
                        summaryMetricsGrid(catalog: catalog)
                        accountsPreviewSection(catalog: catalog)
                        if viewModel.isDemoMode {
                            demoInboxPreviewSection
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable {
                await viewModel.refreshProfilesAndCatalog()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        viewModel.isShowingProfileSwitcher = true
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: viewModel.activeProfile.displayColorHex))
                                .frame(width: 9, height: 9)

                            Text(viewModel.activeProfile.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text("· \(viewModel.activeProfile.currency.uppercased())")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)

                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.secondarySystemFill), in: Capsule())
                    }
                    .accessibilityLabel("Switch Profile")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.refreshCatalog() }
                    } label: {
                        if viewModel.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(viewModel.isBusy)
                    .accessibilityLabel("Refresh Catalog")

                    Button(role: .destructive) {
                        isConfirmingSignOut = true
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityLabel("Sign Out")
                }
            }
            .safeAreaInset(edge: .bottom) {
                addTransactionBottomBar
            }
            .sheet(isPresented: $viewModel.isShowingProfileSwitcher) {
                ProfileSwitcherSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingAddTransaction, onDismiss: {
                viewModel.pendingFormDraft = nil
            }) {
                if let catalog = viewModel.catalog {
                    AddTransactionView(
                        catalog: catalog,
                        profile: viewModel.activeProfile,
                        initialDraft: viewModel.pendingFormDraft
                    ) { transaction in
                        try await viewModel.saveTransaction(transaction)
                    }
                    .id(viewModel.activeProfile.id)
                }
            }
            .sheet(isPresented: $viewModel.isShowingReceiptScanner) {
                if let catalog = viewModel.catalog {
                    ReceiptScannerSheet(
                        catalog: catalog,
                        profile: viewModel.activeProfile
                    ) { transactions in
                        try await viewModel.saveTransactions(transactions)
                    }
                    .id(viewModel.activeProfile.id)
                }
            }
            .sheet(isPresented: $viewModel.isShowingVoiceEntry) {
                if let catalog = viewModel.catalog {
                    VoiceQuickEntrySheet(
                        catalog: catalog,
                        profile: viewModel.activeProfile,
                        onSaveTransaction: { transaction in
                            try await viewModel.saveTransaction(transaction)
                        },
                        onEditInForm: { draft in
                            viewModel.openAddTransaction(with: draft)
                        }
                    )
                    .id(viewModel.activeProfile.id)
                }
            }
            .confirmationDialog(
                viewModel.isDemoMode ? "Exit Demo Mode?" : "Sign out of Google?",
                isPresented: $isConfirmingSignOut,
                titleVisibility: .visible
            ) {
                Button(viewModel.isDemoMode ? "Exit Demo Mode" : "Sign Out", role: .destructive) {
                    viewModel.signOut()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    viewModel.isDemoMode
                        ? "You can re-enter Demo Mode or sign in with Google anytime."
                        : "You can sign back in anytime to sync your PersonalFinanceApp catalog."
                )
            }
            .alert(item: $viewModel.activeAlert) { alert in
                Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
        .toastBanner($viewModel.toastBanner)
    }

    // MARK: - Sections

    private var greetingHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hello, \(viewModel.currentUser?.greetingName ?? "there")")
                .font(.system(size: 32, weight: .bold, design: .rounded))

            if let email = viewModel.currentUser?.email, !email.isEmpty {
                Text(email)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    private func syncStatusCard(catalog: MobileCatalog) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(hex: viewModel.activeProfile.displayColorHex))
                        .frame(width: 9, height: 9)
                    Text(viewModel.isDemoMode ? "\(viewModel.activeProfile.name) (Demo)" : viewModel.activeProfile.name)
                        .font(.subheadline.weight(.semibold))
                }

                Spacer()

                Text("\(catalog.currencySymbol) \(catalog.currency.uppercased())")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(FinanceTheme.skyAccent.opacity(0.14), in: Capsule())
                    .foregroundStyle(FinanceTheme.skyAccent)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Last Updated")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(catalog.formattedUpdatedAt)
                        .font(.caption.weight(.medium))
                }

                HStack {
                    Text("Catalog File")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(viewModel.activeProfile.mobileCatalogFileName)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }

                HStack {
                    Text("Target Inbox")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(viewModel.activeProfile.mobileInboxFileName)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
            }

            if !viewModel.activeOfflineQueue.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "icloud.slash.fill")
                        .foregroundStyle(.orange)
                    Text("\(viewModel.activeOfflineQueue.count) transaction(s) queued offline for this profile")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
                .padding(.vertical, 4)
            }

            Button {
                Task { await viewModel.refreshProfilesAndCatalog() }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(viewModel.isBusy ? (viewModel.loadingStepText ?? "Refreshing...") : "Refresh Profiles & Catalog")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isBusy)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.primary.opacity(0.05), lineWidth: 1)
        }
    }

    private var aiCaptureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("On-Device AI Capture")
                .font(.headline)

            HStack(spacing: 12) {
                Button {
                    viewModel.isShowingReceiptScanner = true
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(FinanceTheme.emeraldAccent.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: "doc.viewfinder.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(FinanceTheme.emeraldAccent)
                        }
                        Text("Scan Bill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Photo → Split or Merge")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.isShowingVoiceEntry = true
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(FinanceTheme.skyAccent.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: "mic.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(FinanceTheme.skyAccent)
                        }
                        Text("Voice & AI")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Speak → Translate JSON")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func summaryMetricsGrid(catalog: MobileCatalog) -> some View {
        HStack(spacing: 12) {
            MetricCard(
                title: "Accounts",
                value: "\(catalog.accounts.count)",
                icon: "building.columns.fill",
                tint: FinanceTheme.skyAccent
            )
            MetricCard(
                title: "Categories",
                value: "\(catalog.categories.count)",
                icon: "square.grid.2x2.fill",
                tint: FinanceTheme.emeraldAccent
            )
            MetricCard(
                title: "Inbox",
                value: "\(viewModel.pendingInboxCount)",
                icon: "tray.full.fill",
                tint: .indigo
            )
        }
    }

    private func accountsPreviewSection(catalog: MobileCatalog) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Synced Accounts")
                .font(.headline)

            VStack(spacing: 10) {
                ForEach(catalog.accounts) { account in
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(FinanceTheme.skyAccent.opacity(0.14))
                                .frame(width: 38, height: 38)
                            Image(systemName: account.type == "credit_card" ? "creditcard.fill" : "banknote.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(FinanceTheme.skyAccent)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)

                            Text(account.institution ?? account.formattedType)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(account.formattedType)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var demoInboxPreviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Generated \(viewModel.activeProfile.mobileInboxFileName)")
                    .font(.headline)
                    .lineLimit(1)

                Spacer()

                Text("\(viewModel.activeDemoTransactions.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(FinanceTheme.emeraldAccent.opacity(0.15), in: Capsule())
                    .foregroundStyle(FinanceTheme.emeraldAccent)
            }

            if viewModel.activeDemoTransactions.isEmpty {
                Text("Tap 'Add Transaction' below to test generating inbox JSON payloads for \(viewModel.activeProfile.name).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(viewModel.demoInboxJSONPreview)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    /// Bottom-anchored CTA for natural one-handed thumb reachability on iPhone 17 Pro Max.
    private var addTransactionBottomBar: some View {
        VStack(spacing: 0) {
            Button {
                viewModel.isShowingAddTransaction = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3.weight(.semibold))
                    Text("Add Transaction")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(
                    LinearGradient(
                        colors: [FinanceTheme.emeraldAccent, Color(red: 0.02, green: 0.59, blue: 0.41)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .foregroundStyle(.white)
                .shadow(color: FinanceTheme.emeraldAccent.opacity(0.3), radius: 14, y: 6)
            }
            .disabled(viewModel.catalog == nil)
            .sensoryFeedback(.impact(weight: .light), trigger: viewModel.isShowingAddTransaction)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(.ultraThinMaterial)
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)

            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#Preview {
    HomeView(viewModel: .previewAuthenticated)
}

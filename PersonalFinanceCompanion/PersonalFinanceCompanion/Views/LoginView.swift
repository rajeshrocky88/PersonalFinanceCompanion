import SwiftUI

struct LoginView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 28) {
                        heroSection
                            .padding(.top, 28)

                        featureHighlights

                        if viewModel.isRestoringSession || viewModel.isBusy {
                            syncStatusCard
                        } else if viewModel.hasIncompleteSyncAfterAuth {
                            missingCatalogRecoveryCard
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }

                bottomActionBar
            }
        }
        .alert(item: $viewModel.activeAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    // MARK: - Subviews

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(.systemBackground),
                FinanceTheme.emeraldAccent.opacity(0.08),
                FinanceTheme.skyAccent.opacity(0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var heroSection: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [FinanceTheme.emeraldAccent, FinanceTheme.skyAccent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 84, height: 84)
                    .shadow(color: FinanceTheme.emeraldAccent.opacity(0.32), radius: 18, y: 10)

                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 8) {
                Text("Finance Companion")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)

                Text("Log expenses, income, and transfers straight to your Google Drive inbox in seconds.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var featureHighlights: some View {
        VStack(spacing: 12) {
            FeatureRow(
                icon: "folder.badge.gearshape",
                tint: FinanceTheme.skyAccent,
                title: "Synced Catalog",
                subtitle: "Reads accounts & categories from My Drive / PersonalFinanceApp"
            )
            FeatureRow(
                icon: "bolt.fill",
                tint: FinanceTheme.emeraldAccent,
                title: "Instant Capture",
                subtitle: "Dynamic form tailored for expenses, income, and transfers"
            )
            FeatureRow(
                icon: "lock.shield.fill",
                tint: .indigo,
                title: "Your Data, Your Drive",
                subtitle: "Appends directly to mobile_transactions.json via Google OAuth"
            )
        }
    }

    private var syncStatusCard: some View {
        HStack(spacing: 14) {
            ProgressView()
                .controlSize(.regular)

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.isRestoringSession ? "Restoring session..." : "Syncing with Google Drive")
                    .font(.subheadline.weight(.semibold))

                Text(viewModel.loadingStepText ?? "Checking Google account & Drive folder...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private var missingCatalogRecoveryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Catalog Sync Incomplete", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Signed in as \(viewModel.currentUser?.email ?? "your Google account"), but PersonalFinanceApp/mobile_catalog.json could not be loaded.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    Task { await viewModel.refreshCatalog() }
                } label: {
                    Label("Retry Sync", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(FinanceTheme.emeraldAccent)

                Button(role: .destructive) {
                    viewModel.signOut()
                } label: {
                    Text("Sign Out")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 10)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var bottomActionBar: some View {
        VStack(spacing: 10) {
            Button {
                Task { await viewModel.signIn() }
            } label: {
                HStack(spacing: 10) {
                    if viewModel.isBusy || viewModel.isRestoringSession {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                            .font(.body.weight(.semibold))
                    }
                    Text("Sign in with Google")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    LinearGradient(
                        colors: [FinanceTheme.emeraldAccent, Color(red: 0.02, green: 0.59, blue: 0.41)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .foregroundStyle(.white)
                .shadow(color: FinanceTheme.emeraldAccent.opacity(0.28), radius: 12, y: 6)
            }
            .disabled(viewModel.isBusy || viewModel.isRestoringSession)
            .sensoryFeedback(.impact(weight: .medium), trigger: viewModel.isBusy)

            Button {
                viewModel.startDemoMode()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                    Text("Try Demo Mode (No OAuth Needed)")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(.primary)
            }
            .disabled(viewModel.isBusy || viewModel.isRestoringSession)

            Text("Requires Google Drive access to read mobile_catalog.json")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(.ultraThinMaterial)
    }
}

private struct FeatureRow: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#Preview {
    LoginView(viewModel: AppViewModel(
        authService: MockGoogleAuthService(user: nil),
        driveService: MockGoogleDriveService()
    ))
}

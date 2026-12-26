import SwiftUI

struct LoginView: View {
    @Bindable var viewModel: AppViewModel

    @State private var selectedSlide: Int = 0
    @State private var heroPulse: Bool = false

    private let slides: [OnboardingSlide] = [
        OnboardingSlide(
            icon: "bolt.fill",
            tint: FinanceTheme.emeraldAccent,
            title: "Effortless Tracking",
            subtitle: "Log expenses, income, and transfers in seconds using your synced accounts and categories."
        ),
        OnboardingSlide(
            icon: "doc.viewfinder.fill",
            tint: FinanceTheme.skyAccent,
            title: "Scan Receipts & Speak",
            subtitle: "Snap a bill photo to split items by category, or speak naturally to fill details automatically."
        ),
        OnboardingSlide(
            icon: "person.2.crop.square.stack.fill",
            tint: .indigo,
            title: "Multi-Profile Google Drive Sync",
            subtitle: "Switch between profiles seamlessly while all your financial data stays private in your Google Drive."
        )
    ]

    var body: some View {
        ZStack {
            backgroundGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 20)

                heroSection
                    .padding(.horizontal, 28)

                Spacer(minLength: 24)

                interactiveCarousel
                    .padding(.bottom, 16)

                if viewModel.isRestoringSession || viewModel.isBusy {
                    syncStatusCard
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else if viewModel.hasIncompleteSyncAfterAuth {
                    missingDataRecoveryCard
                        .padding(.horizontal, 24)
                        .padding(.bottom, 16)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }

                Spacer(minLength: 16)

                bottomActionBar
            }
            .animation(.snappy(duration: 0.25), value: viewModel.isBusy)
            .animation(.snappy(duration: 0.25), value: viewModel.isRestoringSession)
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
        ZStack {
            Color(.systemBackground)

            RadialGradient(
                colors: [FinanceTheme.emeraldAccent.opacity(0.16), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )

            RadialGradient(
                colors: [FinanceTheme.skyAccent.opacity(0.14), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 380
            )
        }
    }

    private var heroSection: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [FinanceTheme.emeraldAccent, FinanceTheme.skyAccent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 92, height: 92)
                    .shadow(color: FinanceTheme.emeraldAccent.opacity(0.30), radius: 20, y: 10)

                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
            }
            .scaleEffect(heroPulse ? 1.06 : 1.0)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: heroPulse)
            .onTapGesture {
                heroPulse.toggle()
                Task {
                    try? await Task.sleep(for: .milliseconds(220))
                    heroPulse = false
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: heroPulse)

            VStack(spacing: 8) {
                Text("Personal Finance")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)

                Text("Log expenses on the go and keep everything synced to your Google Drive.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var interactiveCarousel: some View {
        VStack(spacing: 14) {
            TabView(selection: $selectedSlide) {
                ForEach(Array(slides.enumerated()), id: \.offset) { index, slide in
                    OnboardingSlideCard(slide: slide)
                        .padding(.horizontal, 24)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 158)

            HStack(spacing: 8) {
                ForEach(slides.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == selectedSlide ? FinanceTheme.emeraldAccent : Color.secondary.opacity(0.28))
                        .frame(width: index == selectedSlide ? 22 : 7, height: 7)
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selectedSlide)
                        .onTapGesture {
                            withAnimation(.snappy) {
                                selectedSlide = index
                            }
                        }
                }
            }
            .sensoryFeedback(.selection, trigger: selectedSlide)
        }
    }

    private var syncStatusCard: some View {
        HStack(spacing: 14) {
            ProgressView()
                .controlSize(.regular)

            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.isRestoringSession ? "Welcome back" : "Connecting")
                    .font(.subheadline.weight(.semibold))

                Text(viewModel.loadingStepText ?? "Syncing your Google Drive data…")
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

    private var missingDataRecoveryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Finish Setup in Web App", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("We couldn't find your synced profiles in Google Drive yet. Open your web app once to sync, then tap Try Again.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    Task { await viewModel.refreshProfilesAndCatalog() }
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(FinanceTheme.emeraldAccent)

                Button(role: .destructive) {
                    viewModel.signOut()
                } label: {
                    Text("Switch Account")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 10)
                        .padding(.horizontal, 12)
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

            Text("Syncs privately with your Google Drive")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(.ultraThinMaterial)
    }
}

private struct OnboardingSlide {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
}

private struct OnboardingSlideCard: View {
    let slide: OnboardingSlide

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(slide.tint.opacity(0.15))
                    .frame(width: 44, height: 44)
                Image(systemName: slide.icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(slide.tint)
            }

            Text(slide.title)
                .font(.headline)

            Text(slide.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        }
    }
}

#if DEBUG
#Preview {
    LoginView(viewModel: AppViewModel(
        authService: MockGoogleAuthService(user: nil),
        driveService: MockGoogleDriveService()
    ))
}
#endif

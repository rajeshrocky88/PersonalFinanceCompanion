import SwiftUI

struct ProfileSwitcherSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(viewModel.profiles) { profile in
                        Button {
                            Task { await viewModel.selectProfile(profile) }
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(Color(hex: profile.displayColorHex))
                                    .frame(width: 12, height: 12)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(profile.name)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)

                                        Text("\(profile.currencySymbol) \(profile.currency.uppercased())")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color(hex: profile.displayColorHex).opacity(0.14), in: Capsule())
                                            .foregroundStyle(Color(hex: profile.displayColorHex))
                                    }

                                    Text(profile.mobileInboxFileName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                let queued = viewModel.offlineQueuesByProfileId[profile.id]?.count ?? 0
                                if queued > 0 {
                                    Text("\(queued) queued")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.16), in: Capsule())
                                        .foregroundStyle(.orange)
                                }

                                if profile.id == viewModel.activeProfile.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(FinanceTheme.emeraldAccent)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("Synced Profiles")
                } footer: {
                    Text("Profiles are managed in the Web App. Switching profiles keeps accounts, categories, currency, and inbox files completely isolated.")
                }

                Section {
                    Button {
                        Task { await viewModel.refreshProfilesAndCatalog() }
                    } label: {
                        HStack {
                            Label("Refresh Profiles from Drive", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if viewModel.isBusy {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .disabled(viewModel.isBusy)
                }
            }
            .navigationTitle("Switch Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    ProfileSwitcherSheet(viewModel: .previewAuthenticated)
}

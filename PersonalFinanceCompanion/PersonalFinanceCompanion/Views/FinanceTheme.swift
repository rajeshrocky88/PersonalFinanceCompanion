import SwiftUI

// MARK: - Finance Palette & Hex Color Support

nonisolated enum FinanceTheme {
    static let emeraldAccent = Color(red: 0.06, green: 0.73, blue: 0.51)   // #10B981
    static let skyAccent = Color(red: 0.05, green: 0.65, blue: 0.91)       // #0EA5E9
    static let coralAccent = Color(red: 0.94, green: 0.27, blue: 0.27)     // #EF4444
}

extension Color {
    init(hex: String?, fallback: Color = FinanceTheme.emeraldAccent) {
        guard let hex else {
            self = fallback
            return
        }

        let cleaned = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")

        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            self = fallback
            return
        }

        switch cleaned.count {
        case 6:
            let r = Double((value & 0xFF0000) >> 16) / 255.0
            let g = Double((value & 0x00FF00) >> 8) / 255.0
            let b = Double(value & 0x0000FF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
        case 8:
            let a = Double((value & 0xFF000000) >> 24) / 255.0
            let r = Double((value & 0x00FF0000) >> 16) / 255.0
            let g = Double((value & 0x0000FF00) >> 8) / 255.0
            let b = Double(value & 0x000000FF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
        default:
            self = fallback
        }
    }
}

// MARK: - Category Color Badge

struct CategoryColorBadge: View {
    let category: CatalogCategory
    var size: CGFloat = 24

    var body: some View {
        let tint = Color(hex: category.color)
        ZStack {
            Circle()
                .fill(tint.opacity(0.18))
            Circle()
                .strokeBorder(tint.opacity(0.45), lineWidth: 1)
            Image(systemName: category.sfSymbolName)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Toast Confirmation Banner

struct ToastBannerView: View {
    let banner: ToastBanner

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: banner.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(banner.isSuccess ? FinanceTheme.emeraldAccent : FinanceTheme.coralAccent)

            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                if let subtitle = banner.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
        .padding(.horizontal, 16)
    }
}

private struct ToastBannerModifier: ViewModifier {
    @Binding var banner: ToastBanner?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let banner {
                    ToastBannerView(banner: banner)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onTapGesture {
                            withAnimation(.snappy) {
                                self.banner = nil
                            }
                        }
                        .zIndex(10)
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.82), value: banner)
    }
}

extension View {
    func toastBanner(_ banner: Binding<ToastBanner?>) -> some View {
        modifier(ToastBannerModifier(banner: banner))
    }
}

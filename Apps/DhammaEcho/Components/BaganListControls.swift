import SwiftUI

/// Reusable load-more pagination footer shared across Explore, Collections, and TeacherDetail.
struct BaganLoadMoreFooter: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Text("Load More")
            }
        }
        .buttonStyle(BaganSecondaryButtonStyle())
        .padding(.vertical, 12)
    }
}

/// Reusable inline search/filter field with >=44pt clear button hit target on iOS.
struct BaganInlineFilterField: View {
    let placeholder: LocalizedStringKey
    @Binding var text: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        #if os(iOS)
        let clearHit: CGFloat = 44
        #else
        let clearHit: CGFloat = 28
        #endif

        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(palette.inkSubtle)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.subheadline)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.inkSubtle)
                        .frame(minWidth: clearHit, minHeight: clearHit)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, text.isEmpty ? 12 : 2)
        .padding(.vertical, text.isEmpty ? 8 : 2)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(palette.rule, lineWidth: 1)
        )
    }
}

struct BaganSectionHeading: View {
    let title: LocalizedStringKey
    var subtitle: String?
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(BaganTheme.headingFont(size: 20))
                    .foregroundStyle(palette.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.inkMuted)
                }
            }
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.lacquer)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct BaganEmptyCard: View {
    let icon: String
    let title: LocalizedStringKey
    let message: String
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundStyle(palette.inkSubtle)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(BaganPrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 32)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.rule, lineWidth: 1)
        )
    }
}

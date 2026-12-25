import SwiftUI

/// Shared capsule filter pill used across Explore, Teachers, and Collections views.
struct BaganFilterPill: View {
    let title: String
    var systemImage: String?
    let isActive: Bool
    var activeFill: Color?
    var activeForeground: Color?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let fill = isActive ? (activeFill ?? palette.lacquer) : palette.surface
        let fg = isActive ? (activeForeground ?? palette.onLacquer) : palette.inkMuted
        let border = isActive ? (activeFill ?? palette.lacquer).opacity(0.65) : palette.rule

        let label = HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .foregroundStyle(fg)
        .background(fill, in: Capsule())
        .overlay(Capsule().strokeBorder(border, lineWidth: 1))

        if let action {
            Button(action: action) {
                label
            }
            .buttonStyle(.plain)
        } else {
            label
        }
    }
}

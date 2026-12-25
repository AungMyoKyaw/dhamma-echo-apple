import SwiftUI

/// Shared capsule filter pill used across Explore, Teachers, and Collections views.
struct BaganFilterPill: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let isActive: Bool
    var activeFill: Color?
    var activeForeground: Color?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: LocalizedStringKey,
        systemImage: String? = nil,
        isActive: Bool,
        activeFill: Color? = nil,
        activeForeground: Color? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isActive = isActive
        self.activeFill = activeFill
        self.activeForeground = activeForeground
        self.action = action
    }

    init(
        rawTitle: String,
        systemImage: String? = nil,
        isActive: Bool,
        activeFill: Color? = nil,
        activeForeground: Color? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = LocalizedStringKey(rawTitle)
        self.systemImage = systemImage
        self.isActive = isActive
        self.activeFill = activeFill
        self.activeForeground = activeForeground
        self.action = action
    }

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

import DhammaCore
import SwiftUI

struct BaganSidebarView: View {
    @Binding var selectedRoute: AppRoute
    let queueCount: Int
    let offlineCount: Int
    let onQuickJump: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private let discoverRoutes: [AppRoute] = [.home, .explore, .teachers, .collections]
    #if os(macOS)
    private let personalRoutes: [AppRoute] = [.library]
    #else
    private let personalRoutes: [AppRoute] = [.library, .settings]
    #endif

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    #if os(macOS)
                    sidebarHeader(palette: palette)
                    #endif

                    quickJumpButton(palette: palette)

                    sidebarSection(title: "Discover", routes: discoverRoutes, palette: palette)
                    sidebarSection(title: "Personal", routes: personalRoutes, palette: palette)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }

            #if os(macOS)
            Divider().overlay(palette.rule)
            SettingsLink {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape")
                        .font(.subheadline)
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 20)
                    Text("Settings…")
                        .font(.subheadline)
                        .foregroundStyle(palette.ink.opacity(0.86))
                    Spacer()
                    Text("⌘,")
                        .font(.caption2)
                        .foregroundStyle(palette.inkSubtle)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #endif
        }
        #if os(iOS)
        .background(palette.surfaceSoft)
        #endif
    }

    #if os(macOS)
    private func sidebarHeader(palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(palette.lacquerSoft)
                    .frame(width: 28, height: 28)
                Circle()
                    .strokeBorder(palette.gold.opacity(0.8), lineWidth: 1.2)
                    .frame(width: 28, height: 28)
                Circle()
                    .fill(palette.lacquer)
                    .frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Dhamma Echo")
                    .font(BaganTheme.headingFont(size: 16))
                    .foregroundStyle(palette.ink)
                Text("Listening Room")
                    .font(.caption2)
                    .foregroundStyle(palette.inkSubtle)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 2)
    }
    #endif

    private func quickJumpButton(palette: BaganTheme.Palette) -> some View {
        Button(action: onQuickJump) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.inkMuted)
                Text("Quick Jump…")
                    .font(.subheadline)
                    .foregroundStyle(palette.inkMuted)
                Spacer()
                #if os(macOS)
                Text("⌘K")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(palette.inkSubtle)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(palette.rule, lineWidth: 0.75)
                    )
                #endif
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.9),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.rule, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func sidebarSection(title: String, routes: [AppRoute], palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(palette.inkSubtle)
                .padding(.horizontal, 10)
                .padding(.bottom, 3)

            ForEach(routes) { route in
                SidebarRowButton(
                    route: route,
                    isSelected: selectedRoute == route,
                    badgeCount: badgeCount(for: route),
                    action: { selectedRoute = route }
                )
            }
        }
    }

    private func badgeCount(for route: AppRoute) -> Int? {
        guard route == .library else { return nil }
        let total = queueCount + offlineCount
        return total > 0 ? total : nil
    }
}

private struct SidebarRowButton: View {
    let route: AppRoute
    let isSelected: Bool
    let badgeCount: Int?
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: route.systemImage)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? palette.lacquer : palette.inkMuted)
                    .frame(width: 20)

                Text(route.localizedTitle)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? palette.ink : palette.ink.opacity(0.86))

                Spacer(minLength: 4)

                if let badgeCount {
                    Text("\(badgeCount)")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(isSelected ? palette.lacquer : palette.inkSubtle)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? palette.surface.opacity(0.8) : palette.surfaceSoft,
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(rowFill(palette: palette))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? palette.lacquer.opacity(0.28) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.1)) {
                isHovered = hovering
            }
        }
        #endif
    }

    private func rowFill(palette: BaganTheme.Palette) -> Color {
        if isSelected {
            return palette.lacquerSoft
        }
        if isHovered {
            return palette.hoverWash.opacity(0.75)
        }
        return Color.clear
    }
}

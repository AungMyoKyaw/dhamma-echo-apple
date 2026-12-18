import DhammaCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let settings = model.userState.settings

        Form {
            Section("Appearance") {
                Picker(
                    "Theme",
                    selection: Binding(
                        get: { settings.theme },
                        set: { newValue in model.updateSettings { $0.theme = newValue } }
                    )
                ) {
                    ForEach(ThemePreference.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
            }

            Section("Playback & Catalogue") {
                Picker(
                    "Default Speed",
                    selection: Binding(
                        get: { settings.playbackRate },
                        set: { newValue in model.updateSettings { $0.playbackRate = newValue } }
                    )
                ) {
                    ForEach(PlaybackSettings.validRates, id: \.self) { rate in
                        Text(DhammaFormatting.formatRate(rate)).tag(rate)
                    }
                }

                Picker(
                    "Repeat Mode",
                    selection: Binding(
                        get: { settings.repeatMode },
                        set: { newValue in model.updateSettings { $0.repeatMode = newValue } }
                    )
                ) {
                    ForEach(RepeatMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                Picker(
                    "Explore Page Size",
                    selection: Binding(
                        get: { settings.browseLimit },
                        set: { newValue in model.updateSettings { $0.browseLimit = newValue } }
                    )
                ) {
                    ForEach(PlaybackSettings.validBrowseLimits, id: \.self) { count in
                        Text("\(count) talks").tag(count)
                    }
                }
            }

            Section {
                Toggle(
                    "Private iCloud Sync",
                    isOn: Binding(
                        get: { settings.iCloudSyncEnabled },
                        set: { enabled in model.updateSettings { $0.iCloudSyncEnabled = enabled } }
                    )
                )

                HStack {
                    Text("Sync Status")
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(settings.iCloudSyncEnabled ? palette.sage : palette.inkSubtle)
                            .frame(width: 7, height: 7)
                        Text(model.syncManager.status.label)
                            .foregroundStyle(palette.inkMuted)
                    }
                }

                if settings.iCloudSyncEnabled {
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await model.syncManager.syncNow() }
                    }
                }
            } header: {
                Text("iCloud & Devices")
            } footer: {
                Text("Uses your private Apple iCloud database only. No account registration, servers, ads, or telemetry.")
            }

            Section("Privacy & Data Attribution") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Local-First & Strictly Read-Only Catalogue", systemImage: "lock.shield")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.sage)
                    Text(
                        "The bundled dhamma.db catalogue opens strictly read-only. "
                            + "Media streams and offline downloads are restricted to HTTPS on approved Dhamma Download hosts."
                    )
                    .font(.caption)
                    .foregroundStyle(palette.inkMuted)
                }
                .padding(.vertical, 4)

                HStack {
                    Text("Catalogue Index")
                    Spacer()
                    Text("\(DhammaFormatting.formatNumber(model.summary.totalItems)) items")
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        #if os(macOS)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        #endif
        .background(palette.paper)
        .navigationTitle("Settings")
    }
}

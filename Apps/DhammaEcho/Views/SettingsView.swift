import DhammaCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var showAttributionSheet = false
    @State private var showRemoveAllDownloadsConfirm = false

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
                        Text(theme.label(for: model.currentLocale)).tag(theme)
                    }
                }

                Picker(
                    "App Language",
                    selection: Binding(
                        get: { settings.appLanguage },
                        set: { newValue in model.updateSettings { $0.appLanguage = newValue } }
                    )
                ) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.label(for: model.currentLocale)).tag(lang)
                    }
                }

                #if os(macOS)
                Toggle("Show Menu Bar Mini-Player", isOn: $model.showMenuBarExtra)
                #endif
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
                        Text(mode.label(for: model.currentLocale)).tag(mode)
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

                Toggle(
                    "Include Archival Formats",
                    isOn: Binding(
                        get: { settings.includeArchivalFormats },
                        set: { enabled in
                            model.updateSettings { $0.includeArchivalFormats = enabled }
                            Task { await model.refreshCatalogueOverview() }
                        }
                    )
                )

                Toggle(
                    "Sleep Timer Fade-Out",
                    isOn: Binding(
                        get: { settings.sleepTimerFadeOutEnabled },
                        set: { enabled in model.updateSettings { $0.sleepTimerFadeOutEnabled = enabled } }
                    )
                )

                Toggle(
                    "Voice Clarity (Archival Boost)",
                    isOn: Binding(
                        get: { settings.voiceClarityEnabled },
                        set: { enabled in model.updateSettings { $0.voiceClarityEnabled = enabled } }
                    )
                )
            }

            Section("Offline Storage") {
                let totalBytes = model.downloadManager.totalDownloadedBytes(records: model.userState.downloads)
                HStack {
                    Text("Downloaded Files")
                    Spacer()
                    Text("\(model.userState.downloads.count) files · \(DhammaFormatting.formatBytes(totalBytes))")
                        .foregroundStyle(palette.inkMuted)
                        .monospacedDigit()
                }
                if !model.userState.downloads.isEmpty {
                    Button("Remove All Downloads", role: .destructive) {
                        showRemoveAllDownloadsConfirm = true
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
                .disabled(model.isUsingFallbackMemoryStore)

                HStack {
                    Text("Sync Status")
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(settings.iCloudSyncEnabled && !model.isUsingFallbackMemoryStore ? palette.sage : palette.inkSubtle)
                            .frame(width: 7, height: 7)
                        Text(model.syncManager.status.label(for: model.currentLocale))
                            .foregroundStyle(palette.inkMuted)
                    }
                }

                if settings.iCloudSyncEnabled && !model.isUsingFallbackMemoryStore {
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

                if let privacyURL = URL(string: "https://aungmyokyaw.com/apps/dhamma-echo/privacy") {
                    Link(destination: privacyURL) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                }

                if let supportURL = URL(string: "https://aungmyokyaw.com/apps/dhamma-echo/support") {
                    Link(destination: supportURL) {
                        Label("Support & FAQ", systemImage: "questionmark.circle")
                    }
                }

                Button("Catalogue Attribution & Rights", systemImage: "doc.text") {
                    showAttributionSheet = true
                }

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
        .sheet(isPresented: $showAttributionSheet) {
            CatalogueAttributionSheet()
        }
        .confirmationDialog(
            "Remove All Offline Downloads?",
            isPresented: $showRemoveAllDownloadsConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove All Downloads", role: .destructive) {
                Task {
                    await model.downloadManager.removeAllDownloads(records: model.userState.downloads)
                    model.showToast("Removed all offline downloads.")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes locally stored MP3 and PDF files from this device. Your favorites and bookmarks stay intact.")
        }
    }
}

private struct CatalogueAttributionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Catalogue & Media Rights")
                        .font(BaganTheme.headingFont(size: 20))
                        .foregroundStyle(palette.ink)
                    Text(
                        "The PolyForm Noncommercial License 1.0.0 applies only to Dhamma Echo's source code "
                            + "and original project assets."
                    )
                    .font(.subheadline)
                    .foregroundStyle(palette.inkMuted)
                    Text(
                        "It does not grant rights to Resources/dhamma.db, catalogue metadata, teacher names or "
                            + "descriptions, remote audio/video files, or the underlying teachings and recordings. "
                            + "Please confirm redistribution permission and honor attribution requirements of the "
                            + "relevant content owners before publishing."
                    )
                    .font(.subheadline)
                    .foregroundStyle(palette.inkMuted)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(palette.paper)
            .navigationTitle("Attribution")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 320)
        #endif
    }
}

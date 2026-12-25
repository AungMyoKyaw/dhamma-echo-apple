import DhammaCore
import SwiftUI

enum MobileSettingsRoute: Hashable {
    case main
}

@main
struct DhammaEchoApp: App {
    @State private var model: AppModel

    init() {
        #if os(macOS) && DEBUG
        ScenarioMacCapturer.prepareAccessoryModeIfNeeded()
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootShellView(model: model)
                .preferredColorScheme(model.userState.settings.theme.preferredColorScheme)
                .task {
                    await model.bootstrap()
                    #if os(macOS) && DEBUG
                    await ScenarioMacCapturer.captureAndExitIfNeeded(model: model)
                    #endif
                }
                .onOpenURL { url in
                    if url.scheme == "dhammaecho" && url.host == "resume" {
                        model.resumeLastTalk()
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandMenu("Listening") {
                Button("Quick Jump…") { model.isQuickJumpPresented = true }
                    .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button(model.playback.isPlaying ? "Pause" : "Play") { model.resumeLastTalk() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Skip Backward 15s") { model.playback.skip(by: -15) }
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button("Skip Forward 15s") { model.playback.skip(by: 15) }
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("Up Next Queue") { model.isQueuePresented.toggle() }
                    .keyboardShortcut("u", modifiers: .command)
            }

            CommandMenu("Navigate") {
                Button("Home") { model.selectedRoute = .home }.keyboardShortcut("1", modifiers: .command)
                Button("Explore") { model.selectedRoute = .explore }.keyboardShortcut("2", modifiers: .command)
                Button("Teachers") { model.selectedRoute = .teachers }.keyboardShortcut("3", modifiers: .command)
                Button("Collections") { model.selectedRoute = .collections }.keyboardShortcut("4", modifiers: .command)
                Button("Library") { model.selectedRoute = .library }.keyboardShortcut("5", modifiers: .command)
                Button("Settings") { model.selectedRoute = .settings }.keyboardShortcut("6", modifiers: .command)
            }
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView(model: model)
                .preferredColorScheme(model.userState.settings.theme.preferredColorScheme)
                .frame(minWidth: 560, minHeight: 500)
        }
        #endif
    }
}

struct RootShellView: View {
    @Bindable var model: AppModel
    @State private var navigationPath = NavigationPath()
    @State private var homePath = NavigationPath()
    @State private var teachersPath = NavigationPath()
    @State private var collectionsPath = NavigationPath()
    #if os(iOS)
    @State private var splitVisibility: NavigationSplitViewVisibility = .all
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        Group {
            #if os(macOS)
            macOSShell(palette: palette)
            #else
            if horizontalSizeClass == .compact {
                iPhoneTabShell(palette: palette)
            } else {
                iPadSplitShell(palette: palette)
            }
            #endif
        }
        .tint(palette.lacquer)
        .overlay(alignment: .top) {
            if let error = model.bootstrapError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.danger)
                    Text(error)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.dangerSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.danger.opacity(0.4), lineWidth: 1))
                .padding(.top, 8)
            }
        }
        .overlay(alignment: toastAlignment) {
            if let toast = model.toastMessage {
                toastBanner(message: toast, palette: palette)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.toastMessage)
        .sheet(isPresented: $model.isNowPlayingPresented) { NowPlayingSheetView(model: model) }
        .sheet(isPresented: $model.isQueuePresented) { QueueSheetView(model: model) }
        .sheet(isPresented: $model.isVideoPresented) { VideoPlayerSheetView(model: model) }
        .sheet(isPresented: $model.isQuickJumpPresented) {
            QuickJumpView(
                model: model,
                onSelectTeacher: { navigateToTeacher($0) },
                onSelectCollection: { navigateToCollection($0) }
            )
        }
        .sheet(isPresented: pdfPresentedBinding) {
            if let talk = model.activePDFTalk, let url = model.activePDFURL {
                PDFReaderSheetView(talk: talk, url: url, model: model)
            }
        }
        #if DEBUG
        .onChange(of: model.scenarioTeacherDestination) { _, teacher in
            if let teacher { navigateToTeacher(teacher) }
        }
        .onChange(of: model.scenarioCollectionDestination) { _, collection in
            if let collection { navigateToCollection(collection) }
        }
        .onChange(of: model.scenarioOpenMobileSettings) { _, shouldOpen in
            #if os(iOS)
            if shouldOpen && horizontalSizeClass == .compact {
                model.selectedRoute = .home
                homePath = NavigationPath()
                homePath.append(MobileSettingsRoute.main)
            }
            #endif
        }
        #endif
    }

    private var pdfPresentedBinding: Binding<Bool> {
        Binding(
            get: { model.activePDFTalk != nil && model.activePDFURL != nil },
            set: { if !$0 { model.activePDFTalk = nil; model.activePDFURL = nil } }
        )
    }

    private var toastAlignment: Alignment {
        #if os(macOS)
        .bottom
        #else
        .top
        #endif
    }

    private func toastBanner(message: String, palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(palette.lacquer)
                .frame(width: 7, height: 7)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.rule, lineWidth: 1))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 10, y: 4)
        #if os(macOS)
        .padding(.bottom, 98)
        #else
        .padding(.top, 10)
        #endif
        .transition(.move(edge: toastAlignment == .bottom ? .bottom : .top).combined(with: .opacity))
    }

    private func navigateToTeacher(_ teacher: Teacher) {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            model.selectedRoute = .teachers
            teachersPath = NavigationPath()
            teachersPath.append(teacher)
            return
        }
        #endif
        model.selectedRoute = .teachers
        navigationPath = NavigationPath()
        navigationPath.append(teacher)
    }

    private func navigateToCollection(_ collection: CollectionSummary) {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            model.selectedRoute = .collections
            collectionsPath = NavigationPath()
            collectionsPath.append(collection)
            return
        }
        #endif
        model.selectedRoute = .collections
        navigationPath = NavigationPath()
        navigationPath.append(collection)
    }

    // MARK: - macOS Shell

    #if os(macOS)
    private func macOSShell(palette: BaganTheme.Palette) -> some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                BaganSidebarView(
                    selectedRoute: Binding(
                        get: { model.selectedRoute },
                        set: { next in
                            model.selectedRoute = next
                            navigationPath = NavigationPath()
                        }
                    ),
                    queueCount: model.queueTalks.count,
                    offlineCount: model.downloadedTalks.count,
                    onQuickJump: { model.isQuickJumpPresented = true }
                )
                .navigationSplitViewColumnWidth(min: 210, ideal: 232, max: 270)
            } detail: {
                NavigationStack(path: $navigationPath) {
                    routeDestination(model.selectedRoute)
                        .navigationDestination(for: Teacher.self) { teacher in
                            TeacherDetailView(teacherId: teacher.id, model: model)
                        }
                        .navigationDestination(for: CollectionSummary.self) { col in
                            CollectionDetailView(collectionId: col.id, model: model)
                        }
                        .toolbar {
                            ToolbarItemGroup(placement: .primaryAction) {
                                Button {
                                    model.isQuickJumpPresented = true
                                } label: {
                                    Label("Quick Jump", systemImage: "magnifyingglass")
                                }
                                .help("Quick Jump (⌘K)")

                                Button {
                                    cycleTheme()
                                } label: {
                                    Label("Appearance", systemImage: themeIconName)
                                }
                                .help("Switch appearance (\(model.userState.settings.theme.label))")
                            }
                        }
                }
            }

            MacPlayerBarView(model: model)
        }
        .frame(minWidth: 880, minHeight: 620)
        .background(palette.paper)
    }

    private var themeIconName: String {
        switch model.userState.settings.theme {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon.stars"
        }
    }

    private func cycleTheme() {
        let next: ThemePreference = switch model.userState.settings.theme {
        case .system: .light
        case .light: .dark
        case .dark: .system
        }
        model.updateSettings { $0.theme = next }
    }
    #endif

    // MARK: - iOS Shells

    #if os(iOS)
    private func iPhoneTabShell(palette: BaganTheme.Palette) -> some View {
        TabView(selection: $model.selectedRoute) {
            Tab("Home", systemImage: "house", value: AppRoute.home) {
                NavigationStack(path: $homePath) {
                    HomeView(model: model) { teacher in
                        homePath.append(teacher)
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink(value: MobileSettingsRoute.main) {
                                Image(systemName: "gearshape")
                            }
                            .accessibilityLabel("Settings")
                        }
                    }
                    .navigationDestination(for: MobileSettingsRoute.self) { _ in
                        SettingsView(model: model)
                    }
                    .navigationDestination(for: Teacher.self) { teacher in
                        TeacherDetailView(teacherId: teacher.id, model: model)
                    }
                    .navigationDestination(for: CollectionSummary.self) { col in
                        CollectionDetailView(collectionId: col.id, model: model)
                    }
                }
            }

            Tab("Teachers", systemImage: "person.2", value: AppRoute.teachers) {
                NavigationStack(path: $teachersPath) {
                    withCatalogueDestinations(TeachersView(model: model))
                }
            }

            Tab("Collections", systemImage: "square.stack", value: AppRoute.collections) {
                NavigationStack(path: $collectionsPath) {
                    withCatalogueDestinations(CollectionsView(model: model))
                }
            }

            Tab("Library", systemImage: "books.vertical", value: AppRoute.library) {
                NavigationStack {
                    withCatalogueDestinations(LibraryView(model: model))
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink { SettingsView(model: model) } label: {
                                    Image(systemName: "gearshape")
                                }
                                .accessibilityLabel("Settings")
                            }
                        }
                }
            }

            Tab("Explore", systemImage: "magnifyingglass", value: AppRoute.explore, role: .search) {
                NavigationStack {
                    withCatalogueDestinations(ExploreView(model: model))
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessoryModifier(model: model))
        .background(palette.paper)
    }

    private func iPadSplitShell(palette: BaganTheme.Palette) -> some View {
        VStack(spacing: 0) {
            NavigationSplitView(columnVisibility: $splitVisibility) {
                BaganSidebarView(
                    selectedRoute: Binding(
                        get: { model.selectedRoute },
                        set: { next in
                            model.selectedRoute = next
                            navigationPath = NavigationPath()
                        }
                    ),
                    queueCount: model.queueTalks.count,
                    offlineCount: model.downloadedTalks.count,
                    onQuickJump: { model.isQuickJumpPresented = true }
                )
                .navigationTitle("Dhamma Echo")
            } detail: {
                NavigationStack(path: $navigationPath) {
                    routeDestination(model.selectedRoute)
                        .navigationDestination(for: Teacher.self) { teacher in
                            TeacherDetailView(teacherId: teacher.id, model: model)
                        }
                        .navigationDestination(for: CollectionSummary.self) { col in
                            CollectionDetailView(collectionId: col.id, model: model)
                        }
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    model.isQuickJumpPresented = true
                                } label: {
                                    Label("Quick Jump", systemImage: "magnifyingglass")
                                }
                            }
                        }
                }
            }
            .navigationSplitViewStyle(.balanced)

            if model.playback.currentTalk != nil {
                IPadPlayerBarView(model: model)
            }
        }
        .background(palette.paper)
    }
    #endif

    private func withCatalogueDestinations<Content: View>(_ content: Content) -> some View {
        content
            .navigationDestination(for: Teacher.self) { TeacherDetailView(teacherId: $0.id, model: model) }
            .navigationDestination(for: CollectionSummary.self) { CollectionDetailView(collectionId: $0.id, model: model) }
    }

    @ViewBuilder
    private func routeDestination(_ route: AppRoute) -> some View {
        switch route {
        case .home:
            HomeView(model: model) { teacher in
                navigationPath.append(teacher)
            }
        case .explore:
            ExploreView(model: model)
        case .teachers:
            TeachersView(model: model)
        case .collections:
            CollectionsView(model: model)
        case .library:
            LibraryView(model: model)
        case .settings:
            SettingsView(model: model)
        }
    }
}

#if os(iOS)
private struct MiniPlayerAccessoryModifier: ViewModifier {
    @Bindable var model: AppModel

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: model.playback.currentTalk != nil) {
                MiniPlayerAccessoryView(model: model)
            }
        } else {
            content.tabViewBottomAccessory {
                if model.playback.currentTalk != nil {
                    MiniPlayerAccessoryView(model: model)
                }
            }
        }
    }
}
#endif

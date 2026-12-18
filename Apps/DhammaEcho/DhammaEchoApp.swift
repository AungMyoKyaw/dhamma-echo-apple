import DhammaCore
import SwiftUI

@main
struct DhammaEchoApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootShellView(model: model)
                .preferredColorScheme(model.userState.settings.theme.preferredColorScheme)
                .task {
                    await model.bootstrap()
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
                Button("Quick Jump…") {
                    model.isQuickJumpPresented = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Divider()

                Button(model.playback.isPlaying ? "Pause" : "Play") {
                    model.resumeLastTalk()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Skip Backward 15s") {
                    model.playback.skip(by: -15)
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Button("Skip Forward 15s") {
                    model.playback.skip(by: 15)
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)

                Divider()

                Button("Up Next Queue") {
                    model.isQueuePresented.toggle()
                }
                .keyboardShortcut("u", modifiers: .command)
            }
        }
        #endif
    }
}

struct RootShellView: View {
    @Bindable var model: AppModel
    @State private var navigationPath = NavigationPath()

    #if os(iOS)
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
            if let toast = model.toastMessage {
                Text(toast)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.onLacquer)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(palette.lacquerStrong, in: Capsule())
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toastMessage)
        .sheet(isPresented: $model.isNowPlayingPresented) {
            NowPlayingSheetView(model: model)
        }
        .sheet(isPresented: $model.isQueuePresented) {
            QueueSheetView(model: model)
        }
        .sheet(isPresented: $model.isVideoPresented) {
            VideoPlayerSheetView(model: model)
        }
        .sheet(isPresented: $model.isQuickJumpPresented) {
            QuickJumpView(
                model: model,
                onSelectTeacher: { teacher in
                    model.selectedRoute = .teachers
                    navigationPath = NavigationPath()
                    navigationPath.append(teacher)
                },
                onSelectCollection: { collection in
                    model.selectedRoute = .collections
                    navigationPath = NavigationPath()
                    navigationPath.append(collection)
                }
            )
        }
        .sheet(
            isPresented: Binding(
                get: { model.activePDFTalk != nil && model.activePDFURL != nil },
                set: { isPresented in
                    if !isPresented {
                        model.activePDFTalk = nil
                        model.activePDFURL = nil
                    }
                }
            )
        ) {
            if let talk = model.activePDFTalk, let url = model.activePDFURL {
                PDFReaderSheetView(talk: talk, url: url, model: model)
            }
        }
    }

    #if os(macOS)
    private func macOSShell(palette: BaganTheme.Palette) -> some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(AppRoute.allCases, selection: Binding(
                    get: { Optional(model.selectedRoute) },
                    set: { next in
                        if let next {
                            model.selectedRoute = next
                            navigationPath = NavigationPath()
                        }
                    }
                )) { route in
                    Label(route.title, systemImage: route.systemImage)
                        .tag(route)
                }
                .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 280)
                .toolbar {
                    ToolbarItem {
                        Button {
                            model.isQuickJumpPresented = true
                        } label: {
                            Label("Quick Jump", systemImage: "magnifyingglass")
                        }
                        .help("Quick Jump (⌘K)")
                    }
                }
            } detail: {
                NavigationStack(path: $navigationPath) {
                    routeDestination(model.selectedRoute)
                        .navigationDestination(for: Teacher.self) { teacher in
                            TeacherDetailView(teacherId: teacher.id, model: model)
                        }
                        .navigationDestination(for: CollectionSummary.self) { col in
                            CollectionDetailView(collectionId: col.id, model: model)
                        }
                }
            }

            MacPlayerBarView(model: model)
        }
        .frame(minWidth: 860, minHeight: 620)
        .background(palette.paper)
    }
    #endif

    #if os(iOS)
    private func iPhoneTabShell(palette: BaganTheme.Palette) -> some View {
        TabView(selection: $model.selectedRoute) {
            Tab("Home", systemImage: "house", value: AppRoute.home) {
                NavigationStack {
                    HomeView(model: model) { teacher in
                        model.selectedRoute = .teachers
                        navigationPath.append(teacher)
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink {
                                SettingsView(model: model)
                            } label: {
                                Image(systemName: "gearshape")
                            }
                        }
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
                NavigationStack(path: $navigationPath) {
                    TeachersView(model: model)
                        .navigationDestination(for: Teacher.self) { teacher in
                            TeacherDetailView(teacherId: teacher.id, model: model)
                        }
                        .navigationDestination(for: CollectionSummary.self) { col in
                            CollectionDetailView(collectionId: col.id, model: model)
                        }
                }
            }

            Tab("Collections", systemImage: "square.stack", value: AppRoute.collections) {
                NavigationStack {
                    CollectionsView(model: model)
                        .navigationDestination(for: CollectionSummary.self) { col in
                            CollectionDetailView(collectionId: col.id, model: model)
                        }
                }
            }

            Tab("Library", systemImage: "books.vertical", value: AppRoute.library) {
                NavigationStack {
                    LibraryView(model: model)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink {
                                    SettingsView(model: model)
                                } label: {
                                    Image(systemName: "gearshape")
                                }
                            }
                        }
                }
            }

            Tab("Explore", systemImage: "magnifyingglass", value: AppRoute.explore, role: .search) {
                NavigationStack {
                    ExploreView(model: model)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerAccessoryModifier(model: model))
        .background(palette.paper)
    }

    private func iPadSplitShell(palette: BaganTheme.Palette) -> some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(AppRoute.allCases, selection: Binding(
                    get: { Optional(model.selectedRoute) },
                    set: { next in
                        if let next {
                            model.selectedRoute = next
                            navigationPath = NavigationPath()
                        }
                    }
                )) { route in
                    Label(route.title, systemImage: route.systemImage)
                        .tag(route)
                }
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
                }
            }

            if model.playback.currentTalk != nil {
                Divider().overlay(palette.rule)
                MiniPlayerAccessoryView(model: model)
                    .background(palette.surface)
            }
        }
    }
    #endif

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
                MiniPlayerAccessoryView(model: model)
            }
        }
    }
}
#endif

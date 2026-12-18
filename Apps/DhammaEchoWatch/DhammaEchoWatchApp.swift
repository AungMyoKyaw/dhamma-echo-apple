import SwiftUI

@main
struct DhammaEchoWatchApp: App {
    @State private var model = WatchAppModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView(model: model)
                .onOpenURL { url in
                    if url.scheme == "dhammaecho" && url.host == "resume" {
                        model.resumeLatest()
                    }
                }
        }
    }
}

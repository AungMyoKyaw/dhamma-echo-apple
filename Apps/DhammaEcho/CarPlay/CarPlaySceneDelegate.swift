#if os(iOS) && canImport(CarPlay)
import CarPlay
import DhammaCore
import Foundation
import UIKit

/// CarPlay audio scene exposing Continue Listening, Offline Downloads, Favorites, and Featured Teachers.
/// Opt-in: switch `CODE_SIGN_ENTITLEMENTS` on iOS to `DhammaEcho-iOS-CarPlay.entitlements`
/// once Apple approves `com.apple.developer.carplay-audio` for the team App ID.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private let playback = PlaybackController()
    private let stateStore = try? UserStateStore(databaseURL: AppStoragePaths.userStateDatabaseURL())
    private let catalogue: CatalogueStore? = {
        guard let url = Bundle.main.url(forResource: "dhamma", withExtension: "db") else { return nil }
        return try? CatalogueStore(databaseURL: url)
    }()

    nonisolated func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        Task { @MainActor in
            self.interfaceController = interfaceController
            let tabBar = await self.buildTabBar()
            _ = try? await interfaceController.setRootTemplate(tabBar, animated: false)
        }
    }

    nonisolated func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        Task { @MainActor in
            self.interfaceController = nil
        }
    }

    private func buildTabBar() async -> CPTabBarTemplate {
        let snapshot = (try? await stateStore?.snapshot()) ?? .empty
        let recentIDs = Array(snapshot.history.prefix(20).map(\.talkId))
        let favoriteIDs = snapshot.favorites.prefix(25).map(\.talkId)
        let downloadIDs = snapshot.downloads.values.sorted(by: { $0.createdAt > $1.createdAt }).map(\.talkId)

        let recents = (try? await catalogue?.talks(ids: recentIDs))?.filter(\.isAudioPlayableNatively) ?? []
        let favorites = (try? await catalogue?.talks(ids: favoriteIDs))?.filter(\.isAudioPlayableNatively) ?? []
        let downloads = (try? await catalogue?.talks(ids: downloadIDs))?.filter(\.isAudioPlayableNatively) ?? []
        let teachers = (try? await catalogue?.featuredTeachers()) ?? []

        let continueTab = makeTalksListTemplate(title: "Continue", imageName: "play.circle", talks: recents, snapshot: snapshot)
        let offlineTab = makeTalksListTemplate(title: "Offline", imageName: "arrow.down.circle", talks: downloads, snapshot: snapshot)
        let favTab = makeTalksListTemplate(title: "Favorites", imageName: "heart", talks: favorites, snapshot: snapshot)
        let teachersTab = makeTeachersListTemplate(teachers: teachers, snapshot: snapshot)

        return CPTabBarTemplate(templates: [continueTab, offlineTab, favTab, teachersTab])
    }

    private func makeTalksListTemplate(
        title: String,
        imageName: String,
        talks: [Talk],
        snapshot: UserStateSnapshot
    ) -> CPListTemplate {
        let items = talks.map { talk -> CPListItem in
            Self.makeTalkItem(talk: talk, delegate: self, snapshot: snapshot)
        }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        template.tabImage = UIImage(systemName: imageName)
        return template
    }

    private func makeTeachersListTemplate(teachers: [Teacher], snapshot: UserStateSnapshot) -> CPListTemplate {
        let items = teachers.map { teacher -> CPListItem in
            Self.makeTeacherItem(teacher: teacher, delegate: self, snapshot: snapshot)
        }
        let template = CPListTemplate(title: "Teachers", sections: [CPListSection(items: items)])
        template.tabImage = UIImage(systemName: "person.2")
        return template
    }

    nonisolated private static func makeTalkItem(
        talk: Talk,
        delegate: CarPlaySceneDelegate,
        snapshot: UserStateSnapshot
    ) -> CPListItem {
        let item = CPListItem(text: talk.displayTitle, detailText: talk.teacherName)
        item.handler = { [weak delegate] _, completion in
            Task { @MainActor [weak delegate] in
                let localURL = snapshot.downloads[talk.id].map {
                    AppStoragePaths.downloadsDirectory().appendingPathComponent($0.fileName)
                }
                let resumePos = snapshot.resumes[talk.id]?.position ?? 0
                delegate?.playback.play(talk: talk, localFileURL: localURL, resumeAt: resumePos)
            }
            completion()
        }
        return item
    }

    nonisolated private static func makeTeacherItem(
        teacher: Teacher,
        delegate: CarPlaySceneDelegate,
        snapshot: UserStateSnapshot
    ) -> CPListItem {
        let item = CPListItem(text: teacher.name, detailText: "\(teacher.talkCount) talks")
        item.handler = { [weak delegate] _, completion in
            Task { @MainActor [weak delegate] in
                if let detail = try? await delegate?.catalogue?.teacherDetail(id: teacher.id) {
                    let audioTalks = detail.topTalks.filter(\.isAudioPlayableNatively)
                    if let list = delegate?.makeTalksListTemplate(
                        title: teacher.name,
                        imageName: "person.2",
                        talks: audioTalks,
                        snapshot: snapshot
                    ) {
                        _ = try? await delegate?.interfaceController?.pushTemplate(list, animated: true)
                    }
                }
            }
            completion()
        }
        return item
    }
}
#endif

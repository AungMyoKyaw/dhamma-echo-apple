#if os(iOS) && canImport(CarPlay)
import CarPlay
import DhammaCore
import Foundation
import UIKit

/// CarPlay audio scene sharing `AppModel.shared` so Phone and CarPlay share one `PlaybackController`,
/// history/resume persistence, and Now Playing template.
/// Opt-in: run `python3 scripts/configure-carplay.py --enable` once Apple approves
/// `com.apple.developer.carplay-audio` for the App ID.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    private var appModel: AppModel {
        AppModel.shared
    }

    nonisolated func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        Task { @MainActor in
            self.interfaceController = interfaceController
            await self.appModel.refreshUserState()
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
        let model = appModel
        let recents = model.recentTalks.filter(\.isAudioPlayableNatively).prefix(20)
        let favorites = model.favoriteTalks.filter(\.isAudioPlayableNatively).prefix(25)
        let downloads = model.downloadedTalks.filter(\.isAudioPlayableNatively)
        let teachers = (try? await model.catalogue?.featuredTeachers(playableOnly: true)) ?? []

        let continueTab = makeTalksListTemplate(title: "Continue", imageName: "play.circle", talks: Array(recents))
        let offlineTab = makeTalksListTemplate(title: "Offline", imageName: "arrow.down.circle", talks: downloads)
        let favTab = makeTalksListTemplate(title: "Favorites", imageName: "heart", talks: Array(favorites))
        let teachersTab = makeTeachersListTemplate(teachers: teachers)

        return CPTabBarTemplate(templates: [continueTab, offlineTab, favTab, teachersTab])
    }

    private func makeTalksListTemplate(title: String, imageName: String, talks: [Talk]) -> CPListTemplate {
        let items = talks.map { Self.makeTalkItem(talk: $0, delegate: self) }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        template.tabImage = UIImage(systemName: imageName)
        return template
    }

    private func makeTeachersListTemplate(teachers: [Teacher]) -> CPListTemplate {
        let items = teachers.map { Self.makeTeacherItem(teacher: $0, delegate: self) }
        let template = CPListTemplate(title: "Teachers", sections: [CPListSection(items: items)])
        template.tabImage = UIImage(systemName: "person.2")
        return template
    }

    nonisolated private static func makeTalkItem(talk: Talk, delegate: CarPlaySceneDelegate) -> CPListItem {
        let item = CPListItem(text: talk.displayTitle, detailText: talk.teacherName)
        item.handler = { [weak delegate] _, completion in
            Task { @MainActor [weak delegate] in
                guard let delegate else { return }
                delegate.appModel.play(talk: talk)
                _ = try? await delegate.interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true)
            }
            completion()
        }
        return item
    }

    nonisolated private static func makeTeacherItem(teacher: Teacher, delegate: CarPlaySceneDelegate) -> CPListItem {
        let item = CPListItem(text: teacher.name, detailText: "\(teacher.talkCount) talks")
        item.handler = { [weak delegate] _, completion in
            Task { @MainActor [weak delegate] in
                guard let delegate else { return }
                let query = SearchQuery(kind: .audio, teacherId: teacher.id, playableOnly: true, limit: 50)
                if let page = try? await delegate.appModel.catalogue?.searchMedia(query) {
                    let audioTalks = page.items.filter(\.isAudioPlayableNatively)
                    let list = delegate.makeTalksListTemplate(title: teacher.name, imageName: "person.2", talks: audioTalks)
                    _ = try? await delegate.interfaceController?.pushTemplate(list, animated: true)
                }
            }
            completion()
        }
        return item
    }
}
#endif

import AppIntents
import DhammaCore
import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct TeacherAppEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Teacher")
    static let defaultQuery = TeacherEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct TeacherEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [TeacherAppEntity] {
        guard let store = Self.openCatalogue() else { return [] }
        let all = (try? await store.teachers()) ?? []
        let lookup = Dictionary(uniqueKeysWithValues: all.map { (String($0.id), $0.name) })
        return identifiers.compactMap { id in
            lookup[id].map { TeacherAppEntity(id: id, name: $0) }
        }
    }

    func suggestedEntities() async throws -> [TeacherAppEntity] {
        guard let store = Self.openCatalogue() else { return [] }
        let featured = (try? await store.featuredTeachers()) ?? []
        return featured.map { TeacherAppEntity(id: String($0.id), name: $0.name) }
    }

    private static func openCatalogue() -> CatalogueStore? {
        guard let url = Bundle.main.url(forResource: "dhamma", withExtension: "db") else { return nil }
        return try? CatalogueStore(databaseURL: url)
    }
}

struct ResumeListeningIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Dhamma Echo"
    static let description = IntentDescription("Resume your most recent Dhamma talk.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let url = URL(string: "dhammaecho://resume") else { return .result() }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        await UIApplication.shared.open(url)
        #endif
        return .result()
    }
}

struct PlayTeacherIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Teacher"
    static let description = IntentDescription("Open a featured teacher's discourses in Dhamma Echo.")
    static let openAppWhenRun = true

    @Parameter(title: "Teacher")
    var teacher: TeacherAppEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let url = URL(string: "dhammaecho://teacher/\(teacher.id)?play=1") else { return .result() }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        await UIApplication.shared.open(url)
        #endif
        return .result()
    }
}

struct DhammaEchoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ResumeListeningIntent(),
            phrases: [
                "Resume \(.applicationName)",
                "Continue listening in \(.applicationName)",
            ],
            shortTitle: "Resume Listening",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: PlayTeacherIntent(),
            phrases: [
                "Play \(\.$teacher) in \(.applicationName)",
            ],
            shortTitle: "Play Teacher",
            systemImageName: "person.wave.2"
        )
    }
}

import DhammaCore
import SwiftUI

struct TeachersView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var teachers: [Teacher] = []
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading && teachers.isEmpty {
                ProgressView("Loading teachers…")
                    .padding(.vertical, 48)
            } else if teachers.isEmpty {
                BaganEmptyCard(
                    icon: "person.2",
                    title: "No teachers found",
                    message: "No teachers matched \"\(searchText)\".",
                    actionTitle: "Clear Search"
                ) {
                    searchText = ""
                }
                .padding(20)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(teachers) { teacher in
                        NavigationLink(value: teacher) {
                            HStack(spacing: 12) {
                                TeacherAvatarView(
                                    teacherId: teacher.id,
                                    teacherName: teacher.name,
                                    size: 48,
                                    isFeatured: teacher.isFeatured
                                )
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                        Text(teacher.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        if teacher.isFeatured {
                                            Image(systemName: "star.fill")
                                                .font(.caption2)
                                                .foregroundStyle(palette.gold)
                                        }
                                    }
                                    if let myanmar = teacher.nameMyanmar {
                                        Text(myanmar)
                                            .font(.caption)
                                            .foregroundStyle(palette.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Text("\(DhammaFormatting.formatNumber(teacher.talkCount)) talks")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(palette.inkSubtle)
                                }
                                Spacer(minLength: 4)
                            }
                            .padding(12)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(teacher.isFeatured ? palette.gold.opacity(0.45) : palette.rule, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .frame(maxWidth: 1200)
                .frame(maxWidth: .infinity)
            }
        }
        .background(palette.paper)
        .navigationTitle("Teachers")
        .searchable(text: $searchText, prompt: "Filter teachers")
        .task(id: searchText) {
            await loadTeachers()
        }
    }

    private func loadTeachers() async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        teachers = (try? await catalogue.teachers(filter: searchText.isEmpty ? nil : searchText)) ?? []
        isLoading = false
    }
}

struct TeacherDetailView: View {
    let teacherId: Int64
    @Bindable var model: AppModel
    @State private var detail: TeacherDetail?
    @State private var isLoading = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading {
                ProgressView("Loading teacher…")
                    .padding(.vertical, 48)
            } else if let detail {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        TeacherAvatarView(
                            teacherId: detail.id,
                            teacherName: detail.name,
                            size: 72,
                            isFeatured: detail.isFeatured
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(detail.name)
                                .font(BaganTheme.displayFont(size: 24))
                                .foregroundStyle(palette.ink)
                            if let myanmar = detail.nameMyanmar {
                                Text(myanmar)
                                    .font(.subheadline)
                                    .foregroundStyle(palette.inkMuted)
                            }
                            Text("\(DhammaFormatting.formatNumber(detail.talkCount)) talks in catalogue")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.gold)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.rule, lineWidth: 1)
                    )

                    if let description = detail.description {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                            .lineSpacing(4)
                    }

                    if !detail.collections.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            BaganSectionHeading(title: "Collections", subtitle: "\(detail.collections.count) series")
                            ForEach(detail.collections) { collection in
                                NavigationLink(value: collection) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(collection.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(palette.ink)
                                                .lineSpacing(3)
                                            Text("\(DhammaFormatting.formatNumber(collection.talkCount)) talks")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(palette.inkSubtle)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundStyle(palette.inkSubtle)
                                    }
                                    .padding(12)
                                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(palette.rule, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !detail.topTalks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                BaganSectionHeading(title: "Talks", subtitle: "Showing up to 200 talks")
                                Spacer()
                                Button("Play All", systemImage: "play.fill") {
                                    model.playCollection(detail.topTalks)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.lacquer)
                                .controlSize(.small)
                            }

                            LazyVStack(spacing: 8) {
                                ForEach(detail.topTalks) { talk in
                                    TalkRowView(talk: talk, model: model)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 1200, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                BaganEmptyCard(
                    icon: "person.slash",
                    title: "Teacher unavailable",
                    message: "This teacher could not be loaded from the catalogue."
                )
                .padding(20)
            }
        }
        .background(palette.paper)
        .navigationTitle(detail?.name ?? "Teacher")
        .task(id: teacherId) {
            isLoading = true
            detail = try? await model.catalogue?.teacherDetail(id: teacherId)
            isLoading = false
        }
    }
}

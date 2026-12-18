import DhammaCore
import SwiftUI

struct TeachersView: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @State private var featuredOnly = false
    @State private var teachers: [Teacher] = []
    @State private var isLoading = false

    @Environment(\.colorScheme) private var colorScheme

    private var displayedTeachers: [Teacher] {
        featuredOnly ? teachers.filter(\.isFeatured) : teachers
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        VStack(spacing: 0) {
            filterHeader(palette: palette)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(palette.paper)

            Divider().overlay(palette.rule)

            ScrollView {
                if isLoading && teachers.isEmpty {
                    ProgressView("Loading teachers…")
                        .padding(.vertical, 48)
                } else if displayedTeachers.isEmpty {
                    BaganEmptyCard(
                        icon: "person.2",
                        title: "No teachers found",
                        message: searchText.isEmpty
                            ? "No teachers matched the current filter."
                            : "No teachers matched \"\(searchText)\".",
                        actionTitle: "Show All Teachers"
                    ) {
                        searchText = ""
                        featuredOnly = false
                    }
                    .padding(20)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                        ForEach(displayedTeachers) { teacher in
                            NavigationLink(value: teacher) {
                                TeacherDirectoryCard(teacher: teacher)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 1160)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(palette.paper)
        }
        .navigationTitle("Teachers")
        .searchable(text: $searchText, prompt: "Filter teachers")
        .onAppear {
            #if DEBUG
            if model.scenarioTeachersFeaturedOnly { featuredOnly = true }
            #endif
        }
        .task(id: searchText) {
            await loadTeachers()
        }
    }

    private func filterHeader(palette: BaganTheme.Palette) -> some View {
        HStack(spacing: 8) {
            filterPill(title: "All Teachers", selected: !featuredOnly, palette: palette) {
                featuredOnly = false
            }
            filterPill(title: "Featured", systemImage: "star.fill", selected: featuredOnly, palette: palette) {
                featuredOnly = true
            }
            Spacer()
            Text("\(DhammaFormatting.formatNumber(displayedTeachers.count)) teachers")
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.inkMuted)
        }
        .frame(maxWidth: 1160)
        .frame(maxWidth: .infinity)
    }

    private func filterPill(
        title: String,
        systemImage: String? = nil,
        selected: Bool,
        palette: BaganTheme.Palette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage).font(.caption2)
                }
                Text(title).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? palette.lacquer : palette.surface, in: Capsule())
            .foregroundStyle(selected ? palette.onLacquer : palette.inkMuted)
            .overlay(Capsule().strokeBorder(selected ? palette.lacquer : palette.rule, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadTeachers() async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        teachers = (try? await catalogue.teachers(filter: searchText.isEmpty ? nil : searchText)) ?? []
        isLoading = false
    }
}

private struct TeacherDirectoryCard: View {
    let teacher: Teacher
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        HStack(spacing: 12) {
            TeacherAvatarView(
                teacherId: teacher.id,
                teacherName: teacher.name,
                size: 50,
                isFeatured: teacher.isFeatured
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    Text(teacher.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .lineSpacing(3)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if teacher.isFeatured {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(palette.gold)
                            .padding(.top, 2)
                    }
                }
                if let myanmar = teacher.nameMyanmar, myanmar != teacher.name {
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
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isHovered ? palette.lacquer : palette.inkSubtle.opacity(0.6))
        }
        .padding(13)
        .background(
            isHovered ? palette.surfaceSoft : palette.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    teacher.isFeatured ? palette.gold.opacity(isHovered ? 0.7 : 0.45) : palette.rule,
                    lineWidth: 1
                )
        )
        #if os(macOS)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        #endif
    }
}

struct TeacherDetailView: View {
    let teacherId: Int64
    @Bindable var model: AppModel
    @State private var detail: TeacherDetail?
    @State private var talkFilter = ""
    @State private var isLoading = true

    @Environment(\.colorScheme) private var colorScheme

    private var filteredTalks: [Talk] {
        guard let detail else { return [] }
        let query = talkFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return detail.topTalks }
        return detail.topTalks.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query)
                || $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)

        ScrollView {
            if isLoading {
                ProgressView("Loading teacher…")
                    .padding(.vertical, 48)
            } else if let detail {
                VStack(alignment: .leading, spacing: 22) {
                    teacherHeroCard(detail: detail, palette: palette)

                    if let description = detail.description, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                            .lineSpacing(4)
                    }

                    if !detail.collections.isEmpty {
                        collectionsSection(detail: detail, palette: palette)
                    }

                    if !detail.topTalks.isEmpty {
                        talksSection(detail: detail, palette: palette)
                    }
                }
                .padding(18)
                .frame(maxWidth: 1160, alignment: .leading)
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
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: teacherId) {
            isLoading = true
            detail = try? await model.catalogue?.teacherDetail(id: teacherId)
            isLoading = false
        }
    }

    private func teacherHeroCard(detail: TeacherDetail, palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                TeacherAvatarView(
                    teacherId: detail.id,
                    teacherName: detail.name,
                    size: 76,
                    isFeatured: detail.isFeatured
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text(detail.name)
                        .font(BaganTheme.displayFont(size: 23))
                        .foregroundStyle(palette.ink)
                        .lineSpacing(3)
                    if let myanmar = detail.nameMyanmar, myanmar != detail.name {
                        Text(myanmar)
                            .font(.subheadline)
                            .foregroundStyle(palette.inkMuted)
                    }
                    HStack(spacing: 8) {
                        Text("\(DhammaFormatting.formatNumber(detail.talkCount)) talks")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.gold)
                        if !detail.collections.isEmpty {
                            Text("·").foregroundStyle(palette.inkSubtle)
                            Text("\(detail.collections.count) collections")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.inkMuted)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            if !detail.topTalks.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        model.playCollection(detail.topTalks)
                    } label: {
                        Label("Play All", systemImage: "play.fill")
                    }
                    .buttonStyle(BaganPrimaryButtonStyle(compact: true))

                    Button {
                        model.enqueueAll(detail.topTalks)
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }
                    .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                }
            }
        }
        .padding(16)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(detail.isFeatured ? palette.gold.opacity(0.45) : palette.rule, lineWidth: 1)
        )
    }

    private func collectionsSection(detail: TeacherDetail, palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            BaganSectionHeading(title: "Collections", subtitle: "\(detail.collections.count) series")
            LazyVStack(spacing: 8) {
                ForEach(detail.collections) { collection in
                    NavigationLink(value: collection) {
                        HStack(spacing: 10) {
                            Image(systemName: "square.stack.fill")
                                .font(.subheadline)
                                .foregroundStyle(palette.gold)
                                .frame(width: 32, height: 32)
                                .background(palette.goldSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(collection.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.ink)
                                    .lineSpacing(3)
                                    .multilineTextAlignment(.leading)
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
    }

    private func talksSection(detail: TeacherDetail, palette: BaganTheme.Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                BaganSectionHeading(
                    title: "Talks",
                    subtitle: detail.talkCount > detail.topTalks.count
                        ? "Showing first \(detail.topTalks.count) of \(DhammaFormatting.formatNumber(detail.talkCount))"
                        : "\(detail.topTalks.count) talks"
                )
                Spacer()
            }

            if detail.topTalks.count > 10 {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(palette.inkSubtle)
                    TextField("Filter talks by title…", text: $talkFilter)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !talkFilter.isEmpty {
                        Button { talkFilter = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.inkSubtle)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(palette.rule, lineWidth: 1)
                )
            }

            LazyVStack(spacing: 8) {
                ForEach(filteredTalks) { talk in
                    TalkRowView(talk: talk, model: model)
                }
            }
        }
    }
}

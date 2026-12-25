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
            BaganFilterPill(title: "All Teachers", isActive: !featuredOnly) {
                featuredOnly = false
            }
            BaganFilterPill(title: "Featured", systemImage: "star.fill", isActive: featuredOnly) {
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

    private func loadTeachers() async {
        guard let catalogue = model.catalogue else { return }
        isLoading = true
        let playableOnly = !model.userState.settings.includeArchivalFormats
        teachers = (try? await catalogue.teachers(
            filter: searchText.isEmpty ? nil : searchText,
            playableOnly: playableOnly
        )) ?? []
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
    @State private var talksPage: SearchPage = .empty
    @State private var isLoadingTalks = false
    @State private var isLoading = true

    @Environment(\.colorScheme) private var colorScheme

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

                    if detail.talkCount > 0 || !talksPage.items.isEmpty {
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
            let playableOnly = !model.userState.settings.includeArchivalFormats
            detail = try? await model.catalogue?.teacherDetail(id: teacherId, playableOnly: playableOnly)
            await loadTalks(reset: true)
            isLoading = false
        }
        .task(id: talkFilter) {
            guard detail != nil else { return }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            await loadTalks(reset: true)
        }
    }

    private func loadTalks(reset: Bool) async {
        guard let catalogue = model.catalogue else { return }
        isLoadingTalks = true
        let offset = reset ? 0 : talksPage.items.count
        let playableOnly = !model.userState.settings.includeArchivalFormats
        let query = SearchQuery(
            text: talkFilter,
            teacherId: teacherId,
            playableOnly: playableOnly,
            limit: model.userState.settings.browseLimit,
            offset: offset
        )
        let result = (try? await catalogue.searchMedia(query)) ?? .empty
        if reset {
            talksPage = result
        } else {
            talksPage = SearchPage(items: talksPage.items + result.items, total: result.total)
        }
        isLoadingTalks = false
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

            if !talksPage.items.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        model.playCollection(talksPage.items)
                    } label: {
                        Label("Play All", systemImage: "play.fill")
                    }
                    .buttonStyle(BaganPrimaryButtonStyle(compact: true))

                    Button {
                        model.enqueueAll(talksPage.items)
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
                    subtitle: talksPage.items.count < talksPage.total
                        ? "Showing \(DhammaFormatting.formatNumber(talksPage.items.count)) "
                            + "of \(DhammaFormatting.formatNumber(talksPage.total))"
                        : "\(DhammaFormatting.formatNumber(talksPage.total)) talks"
                )
                Spacer()
            }

            if detail.talkCount > 10 || !talkFilter.isEmpty {
                BaganInlineFilterField(placeholder: "Filter talks by title…", text: $talkFilter)
            }

            LazyVStack(spacing: 8) {
                ForEach(talksPage.items) { talk in
                    TalkRowView(talk: talk, model: model)
                        .onAppear {
                            if talk.id == talksPage.items.last?.id,
                               talksPage.items.count < talksPage.total,
                               !isLoadingTalks {
                                Task { await loadTalks(reset: false) }
                            }
                        }
                }
            }

            if talksPage.items.count < talksPage.total {
                BaganLoadMoreFooter(isLoading: isLoadingTalks) {
                    Task { await loadTalks(reset: false) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

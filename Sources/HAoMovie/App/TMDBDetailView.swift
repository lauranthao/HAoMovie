import SwiftUI

/// TMDB detail page: `GET /v1/details` by id, with cast, stills, seasons,
/// linked source videos and recommendations. No playback lives here — a
/// source video opens the existing title search (`store.searchVideos`).
/// Every section renders only when its data exists; a failed load shows a
/// retry button and nothing else.
///
/// "Not This Title?" (only when `linkContext` is set — the page was reached
/// from a matched title) opens a TMDB search to pick another title, links it
/// (`POST /v1/link`) and reloads this page in place for the picked title.
struct TMDBDetailView: View {
    let type: TMDBMediaType
    let id: Int
    /// Season to open for TV (from a match); nil loads the default season.
    let initialSeason: Int?
    /// The correction context, when this page was reached from a matched title.
    /// Nil on plain TMDB pages (search, shelves): there is no match to correct,
    /// so no button appears.
    let linkContext: TMDBLinkContext?

    @Environment(Store.self) private var store
    @State private var details: TMDBDetails?
    @State private var sources: [TMDBSourcesEntry] = []
    @State private var loadError: TMDBClientError?
    @State private var selectedSeason: Int?
    /// The title actually shown: picking another title swaps these in place.
    @State private var shownType: TMDBMediaType
    @State private var shownId: Int
    /// The last link failure, shown under the "Not This Title?" button.
    @State private var linkError: TMDBClientError?
    /// The manual title picker.
    @State private var showingTitlePicker = false

    init(type: TMDBMediaType, id: Int, season: Int? = nil, linkContext: TMDBLinkContext? = nil) {
        self.type = type
        self.id = id
        self.initialSeason = season
        self.linkContext = linkContext
        _selectedSeason = State(initialValue: season)
        _shownType = State(initialValue: type)
        _shownId = State(initialValue: id)
    }

    var body: some View {
        Group {
            if let details {
                detailScroll(details)
            } else if loadError != nil {
                VStack(spacing: 16) {
                    Text(L10n.text("Search couldn't load. Please try again."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button(L10n.text("Retry")) { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                ProgressView()
            }
        }
        .navigationTitle(details?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(shownType.rawValue)-\(shownId)") { await load() }
        #if os(tvOS)
        .fullScreenCover(isPresented: $showingTitlePicker) { titlePicker }
        #else
        .sheet(isPresented: $showingTitlePicker) { titlePicker }
        #endif
    }

    private func load() async {
        loadError = nil
        // A failed reload must not leave the previous title on screen: the
        // body shows `details` whenever it is set, so clear it first.
        details = nil
        do {
            let loaded = try await TMDBClient().details(type: shownType, id: shownId, season: selectedSeason)
            details = loaded
            if selectedSeason == nil { selectedSeason = loaded.season?.number }
            sources = (try? await TMDBClient().sources(type: shownType, id: shownId)) ?? []
        } catch let error as TMDBClientError {
            loadError = error
        } catch {
            loadError = .network(error.localizedDescription)
        }
    }

    /// Links a viewer-picked title (`POST /v1/link`) and shows it on this page.
    /// Without a link context there is nothing to link, so the pick just
    /// reloads the page. A failed link shows its error and leaves the page.
    private func pickTitle(_ card: TMDBCard) async {
        linkError = nil
        do {
            if let context = linkContext {
                try await TMDBClient().link(context.link(for: card, season: shownType == .tv ? selectedSeason : nil))
            }
            selectedSeason = nil
            if card.mediaType == shownType, card.id == shownId {
                await load()
            } else {
                shownType = card.mediaType
                shownId = card.id
            }
        } catch let error as TMDBClientError {
            linkError = error
        } catch {
            linkError = .network(error.localizedDescription)
        }
    }

    /// The manual title picker: TMDB search in pick-a-title mode.
    private var titlePicker: some View {
        NavigationStack {
            TMDBSearchView(onPick: { card in
                showingTitlePicker = false
                Task { await pickTitle(card) }
            })
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Cancel")) { showingTitlePicker = false }
                }
            }
        }
    }

    private func loadSeason(_ number: Int) async {
        selectedSeason = number
        await load()
    }

    @ViewBuilder
    private func detailScroll(_ details: TMDBDetails) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                backdrop(details)
                VStack(alignment: .leading, spacing: 8) {
                    Text(details.name)
                        .font(.system(size: 28, weight: .bold))
                    if details.originalName != details.name, !details.originalName.isEmpty {
                        Text(details.originalName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(metadataLine(details))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let trailerURL = details.trailer?.url {
                        Link(destination: trailerURL) {
                            Label(L10n.text("Trailer"), systemImage: "play.circle")
                        }
                        .buttonStyle(.bordered)
                    }
                    if linkContext != nil {
                        Button(L10n.text("Not This Title?")) { showingTitlePicker = true }
                            .buttonStyle(.bordered)
                        if let linkError {
                            Text(linkError.localizedDescription)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                if !details.overview.isEmpty {
                    Text(details.overview)
                        .font(.body)
                        .padding(.horizontal, 16)
                }
                if !details.cast.isEmpty {
                    TMDBPersonRail(title: L10n.text("Cast"), people: details.cast)
                }
                if !details.stills.isEmpty {
                    TMDBStillsRail(title: L10n.text("Stills"), stills: details.stills)
                }
                if shownType == .tv, !details.seasons.isEmpty {
                    seasonsSection(details)
                }
                if !details.crew.isEmpty || !details.studios.isEmpty || !details.networks.isEmpty {
                    factsSection(details)
                }
                if store.subscription != nil, !sources.isEmpty {
                    sourceVideosSection
                }
                if !details.recommendations.isEmpty {
                    TMDBCardRail(title: L10n.text("You May Like"), cards: details.recommendations)
                }
                Text(L10n.text("This product uses the TMDB API but is not endorsed or certified by TMDB."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func backdrop(_ details: TMDBDetails) -> some View {
        let url = details.heroPoster ?? details.backdrop ?? details.poster
        ZStack(alignment: .bottomLeading) {
            PosterImage(url: url)
                .frame(height: 240)
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.55)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
        }
    }

    private func metadataLine(_ details: TMDBDetails) -> String {
        var parts: [String] = []
        if let year = details.year { parts.append(String(year)) }
        if let runtime = details.runtime {
            if runtime >= 60 {
                parts.append(L10n.text("%lldh %lldm", runtime / 60, runtime % 60))
            } else {
                parts.append(L10n.text("%lld min", runtime))
            }
        }
        if let rating = details.rating {
            parts.append(String(format: "TMDB %.1f", rating))
        }
        if !details.genres.isEmpty { parts.append(details.genres.joined(separator: " · ")) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func seasonsSection(_ details: TMDBDetails) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("%lld Seasons", details.seasons.count))
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(details.seasons) { season in
                        Button {
                            Task { await loadSeason(season.number) }
                        } label: {
                            Text(season.name)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selectedSeason == season.number
                                            ? Color.accentColor : Color.primary.opacity(0.12))
                                .foregroundStyle(selectedSeason == season.number ? Color.white : Color.primary)
                                .clipShape(.capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            if let season = details.season {
                TMDBEpisodeRows(season: season)
            }
        }
    }

    @ViewBuilder
    private func factsSection(_ details: TMDBDetails) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Information"))
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 8) {
                if let director = details.crew.first(where: { $0.role == "Director" }) {
                    factRow(L10n.text("Directed By"), director.name)
                }
                if let creator = details.crew.first(where: { $0.role == "Creator" }) {
                    factRow(L10n.text("Created By"), creator.name)
                }
                if !details.networks.isEmpty {
                    factRow(L10n.text("Network"), details.networks.joined(separator: ", "))
                }
                let studioNames = details.studios.map(\.name)
                if !studioNames.isEmpty {
                    factRow(L10n.text("Studio"), studioNames.joined(separator: ", "))
                }
                if let date = details.date {
                    factRow(shownType == .tv ? L10n.text("First Aired") : L10n.text("Released"), date)
                }
                if !details.countries.isEmpty {
                    factRow(L10n.text("Country or Region"), details.countries.joined(separator: ", "))
                }
                if !details.originalName.isEmpty, details.originalName != details.name {
                    factRow(L10n.text("Original Title"), details.originalName)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func factRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.subheadline)
        }
    }

    private var sourceVideosSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Source Videos"))
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(sources) { entry in
                    Button {
                        store.searchVideos(entry.title)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.sourceName)
                                    .font(.subheadline)
                                Text(entry.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

/// One TMDB person page: `GET /v1/catalog/search?mode=profile` — photo, facts, biography, works.
struct TMDBPersonView: View {
    let personId: Int

    @State private var profile: TMDBProfile?
    @State private var loadError: TMDBClientError?

    var body: some View {
        Group {
            if let profile {
                profileScroll(profile)
            } else if loadError != nil {
                VStack(spacing: 16) {
                    Text(L10n.text("Search couldn't load. Please try again."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button(L10n.text("Retry")) { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                ProgressView()
            }
        }
        .navigationTitle(profile?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: personId) { await load() }
    }

    private func load() async {
        loadError = nil
        do {
            profile = try await TMDBClient().profile(id: personId)
        } catch let error as TMDBClientError {
            loadError = error
        } catch {
            loadError = .network(error.localizedDescription)
        }
    }

    @ViewBuilder
    private func profileScroll(_ profile: TMDBProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    PosterImage(url: profile.profile)
                        .frame(width: 96, height: 96)
                        .clipShape(.circle)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name)
                            .font(.system(size: 24, weight: .bold))
                        if let department = profile.department {
                            Text(department)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let birthday = profile.birthday {
                            Text(birthday)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let birthplace = profile.birthplace {
                            Text(birthplace)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                if !profile.biography.isEmpty {
                    Text(profile.biography)
                        .font(.body)
                        .padding(.horizontal, 16)
                }
                if !profile.works.isEmpty {
                    TMDBCardRail(title: L10n.text("Known For"),
                                 cards: profile.works.map(\.item))
                }
            }
            .padding(.bottom, 24)
        }
    }
}

/// Horizontal rail of TMDB title cards. Tapping a card opens its detail page.
/// A card with linked source videos shows how many. Recommendation pages never
/// carry a link context: "Not This Title?" on a recommended title must not
/// link the original video to a different title, so each title's own page
/// alone gets one.
struct TMDBCardRail: View {
    let title: String
    let cards: [TMDBCard]
    var headingSize: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: headingSize, weight: .semibold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(cards) { card in
                        RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PosterImage(url: card.poster)
                                    .frame(width: 112, height: 168)
                                    .clipShape(.rect(cornerRadius: 8))
                                Text(card.name)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                    .frame(width: 112, alignment: .leading)
                                Text(cardMeta(card))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 112, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func cardMeta(_ card: TMDBCard) -> String {
        var parts: [String] = []
        if let year = card.year { parts.append(String(year)) }
        if let rating = card.rating { parts.append(String(format: "%.1f", rating)) }
        if let sources = card.sources, sources > 0 {
            parts.append(L10n.text("%lld sources", sources))
        }
        return parts.joined(separator: " · ")
    }
}

/// Horizontal rail of people: photo, name, role. Tapping a person opens their page.
struct TMDBPersonRail: View {
    let title: String
    let people: [TMDBPersonCredit]
    var headingSize: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: headingSize, weight: .semibold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(people, id: \.identifiableID) { person in
                        personCell(person)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func personCell(_ person: TMDBPersonCredit) -> some View {
        let label = VStack(spacing: 6) {
            PosterImage(url: person.profile)
                .frame(width: 72, height: 72)
                .clipShape(.circle)
            Text(person.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 76)
            if let role = person.role {
                Text(role)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 76)
            }
        }
        if let id = person.id {
            RouteLink { TMDBPersonView(personId: id) } label: { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }
}

/// Horizontal rail of production stills (backdrop-sized images).
struct TMDBStillsRail: View {
    let title: String
    let stills: [URL]
    var headingSize: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: headingSize, weight: .semibold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(stills, id: \.self) { still in
                        PosterImage(url: still)
                            .frame(width: 224, height: 126)
                            .clipShape(.rect(cornerRadius: 8))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

/// One season's episodes as plain rows: number, name, runtime and rating.
/// Shared by the TMDB detail page and the Douban title page's catalog fallback.
struct TMDBEpisodeRows: View {
    let season: TMDBSeasonDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(season.episodes) { episode in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(episode.number)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        if !episode.name.isEmpty {
                            Text(episode.name)
                                .font(.subheadline)
                        }
                        episodeMeta(episode)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
        }
    }

    private func episodeMetaParts(_ episode: TMDBEpisode) -> [String] {
        var parts: [String] = []
        if let runtime = episode.runtime { parts.append(L10n.text("%lld min", runtime)) }
        if let rating = episode.rating { parts.append(String(format: "%.1f", rating)) }
        return parts
    }

    @ViewBuilder
    private func episodeMeta(_ episode: TMDBEpisode) -> some View {
        let parts = episodeMetaParts(episode)
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Full list for one catalog feed (`GET /v1/catalog?feed=…`): a grid of title
/// cards with explicit paging. This is where Discover's TMDB shelf headings
/// and the Networks / Film Studios cells lead.
struct TMDBCatalogListView: View {
    let feed: String
    let title: String

    @State private var cards: [TMDBCard] = []
    @State private var page = 0
    @State private var totalPages = 1
    @State private var isLoading = false
    @State private var loadError: TMDBClientError?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 112, maximum: 160), spacing: 12, alignment: .top)]
    }

    var body: some View {
        Group {
            if cards.isEmpty, isLoading {
                ProgressView()
            } else if cards.isEmpty, loadError != nil {
                VStack(spacing: 16) {
                    Text(L10n.text("Search couldn't load. Please try again."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button(L10n.text("Retry")) { Task { await loadNext() } }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(cards) { card in
                            RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    PosterImage(url: card.poster)
                                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                        .clipShape(.rect(cornerRadius: 8))
                                    Text(card.name)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if let year = card.year {
                                        Text(String(year))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    if page < totalPages {
                        Button {
                            Task { await loadNext() }
                        } label: {
                            if isLoading {
                                ProgressView()
                            } else {
                                Text(L10n.text("Load More"))
                            }
                        }
                        .buttonStyle(.bordered)
                        .padding(.vertical, 16)
                        .disabled(isLoading)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if cards.isEmpty { await loadNext() } }
    }

    private func loadNext() async {
        guard !isLoading, page < totalPages else { return }
        isLoading = true
        loadError = nil
        do {
            let loaded = try await TMDBClient().catalog(feed: feed, page: page + 1)
            cards.append(contentsOf: loaded.items)
            page = loaded.page
            totalPages = loaded.totalPages
        } catch let error as TMDBClientError {
            loadError = error
        } catch {
            loadError = .network(error.localizedDescription)
        }
        isLoading = false
    }
}

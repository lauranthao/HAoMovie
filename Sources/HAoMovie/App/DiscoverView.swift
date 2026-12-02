import SwiftUI

/// Discover: Douban's hot lists as rails, as Yingxia draws them — a heading that opens the whole list,
/// a horizontal rail of covers under it. Tapping a title opens its title page, which searches the
/// viewer's sources for it.
///
/// The TMDB shelves (Featured, Trending, In Theaters, On the Air, Animation, Top Rated, People,
/// Networks, Film Studios) render from the TMDB Worker (`TMDBClient`); a shelf stays hidden until
/// its feed loads, and a failed feed leaves only the retry button. Browse by Genre renders from
/// the app's own TMDB genre tables (`TMDBGenres` — the Worker validates genre ids but has no
/// genre-names endpoint). Following Calendar, the airing calendars and Featured Collections have
/// no Worker endpoint yet, so they stay in `DiscoverSection` but render nothing.
struct DiscoverView: View {
    @Environment(Store.self) private var store
    @State private var model = DiscoverModel()
    @State private var editing = false
    @AppStorage("discover.hiddenSections") private var hiddenSections = ""
    /// Douban's lists are in Chinese: shown by default only when the app is.
    @AppStorage("discover.doubanShown") private var doubanShown = L10n.resolvedLanguage().hasPrefix("zh")

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if model.loading, !model.loaded {
                    ProgressView().frame(maxWidth: .infinity).frame(height: 160)
                }
                ForEach(DiscoverSection.allCases.filter(visible)) { section in
                    sectionView(section)
                }
                if !model.failures.isEmpty || !model.tmdbFailures.isEmpty {
                    Button { Task { await model.load(refresh: true) } } label: {
                        Label(L10n.text("Some lists couldn't load. Try again."), systemImage: "arrow.clockwise")
                            #if !os(tvOS)
                            .font(.subheadline).frame(maxWidth: .infinity).padding()
                            #endif
                    }
                    #if os(tvOS)
                    .controlButton().frame(maxWidth: .infinity)
                    #else
                    .buttonStyle(.plain)
                    #endif
                    .accessibilityIdentifier("discover.retry")
                }
                if !model.loading, model.loaded, model.isEmpty {
                    EmptyResults(symbol: "film", title: L10n.text("No Titles Available"), message: L10n.text("Please try again later."),
                                 action: model.failures.isEmpty ? L10n.text("Try Again") : nil) { Task { await model.load(refresh: true) } }
                }
                if !(model.loading && !model.loaded) {
                    Button { editing = true } label: {
                        Label(L10n.text("Edit Layout"), systemImage: "slider.horizontal.3")
                            #if !os(tvOS)
                            .font(.subheadline).padding(16).glassSurface(.regular, in: Capsule())
                            #endif
                    }
                    #if os(tvOS)
                    .controlButton()
                    #else
                    .buttonStyle(.plain)
                    #endif
                    .frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
            .padding(.bottom, 28)
            #if os(tvOS)
            .pageContainer()
            #else
            .frame(maxWidth: Layout.maxWidth).frame(maxWidth: .infinity)
            #endif
        }
        .screenBackdrop()
        .screenTitle(L10n.text("Discover"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await model.load(refresh: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.loading)
                .accessibilityLabel(L10n.text("Refresh"))
            }
        }
        .refreshable { await model.load(refresh: true) }
        .task { await model.load() }
        .sheet(isPresented: $editing) {
            NavigationStack {
                Form {
                    // Only the sections the page can render are listed; Following, the airing
                    // calendars and Featured Collections still wait on the Worker.
                    ForEach(DiscoverSection.allCases.filter(\.isAvailable)) { section in
                        Toggle(section.title, isOn: shown(section))
                            #if !os(tvOS)
                            .settingsSwitch()
                            #endif
                    }
                }
                .navigationTitle(L10n.text("Edit Layout"))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("Done")) { editing = false } } }
            }.discoverSheetSize(width: 420, height: 560)
        }
    }

    private func visible(_ section: DiscoverSection) -> Bool {
        section == .douban ? doubanShown : !hiddenSections.split(separator: ",").contains(Substring(section.rawValue))
    }

    /// Whether Edit Layout shows the section on the page.
    private func shown(_ section: DiscoverSection) -> Binding<Bool> {
        Binding(get: { visible(section) }, set: { shown in
            if section == .douban { doubanShown = shown; return }
            var hidden = Set(hiddenSections.split(separator: ",").map(String.init))
            if shown { hidden.remove(section.rawValue) } else { hidden.insert(section.rawValue) }
            hiddenSections = hidden.sorted().joined(separator: ",")
        })
    }

    @ViewBuilder private func sectionView(_ section: DiscoverSection) -> some View {
        switch section {
        case .douban: doubanShelves
        case .hero: tmdbShelf(feed: "featured", title: section.title)
        case .trending: tmdbShelf(feed: "trending", title: section.title)
        case .nowPlaying: tmdbShelf(feed: "nowPlaying", title: section.title)
        case .onTheAir: tmdbShelf(feed: "onTheAir", title: section.title)
        case .animation: tmdbShelf(feed: "animation", title: section.title)
        case .rankings: rankingsShelves
        case .people: peopleShelf
        case .networks: brandsShelf(brands: model.collections?.networks ?? [], title: section.title)
        case .companies: brandsShelf(brands: model.collections?.companies ?? [], title: section.title)
        case .genres: genresShelf
        case .following, .airingAnime, .airingSeries, .collections:
            // No Worker endpoint serves these yet.
            EmptyView()
        }
    }

    /// Browse by Genre: the TMDB genre tables as chips, movies then TV. A chip opens
    /// the browse page with that genre picked; the names come from `TMDBGenres`.
    private var genresShelf: some View {
        VStack(alignment: .leading, spacing: 20) {
            genreGroup(title: L10n.text("Movies"), kind: "movie")
            genreGroup(title: L10n.text("Catalog Series"), kind: "tv")
        }
    }

    private func genreGroup(title: String, kind: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeading(title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8, alignment: .leading)], spacing: 8) {
                ForEach(TMDBGenres.genres(for: kind)) { genre in
                    RouteLink { TMDBBrowseView(kind: kind, genre: genre.id) } label: {
                        Text(genre.localizedName)
                            .font(.subheadline)
                            .padding(.horizontal, 14).frame(height: 36)
                            .glassSurface(.regular, in: Capsule())
                    }
                    .tmdbCardButton()
                    .accessibilityIdentifier("discover.genre.\(kind).\(genre.id)")
                }
            }
            .padding(.horizontal, DiscoverLayout.gutter)
        }
    }

    /// One TMDB catalog feed as a shelf, drawn like a Douban shelf: a heading that opens the
    /// whole list, a rail of covers under it. Hidden until its feed loads.
    @ViewBuilder private func tmdbShelf(feed: String, title: String) -> some View {
        let cards = model.tmdb[feed] ?? []
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                #if os(tvOS)
                sectionHeading(title)
                LazyVGrid(columns: Self.gridColumns, spacing: Self.gridRowSpacing) {
                    ForEach(cards) { card in
                        RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: { TMDBTile(card: card) }
                            .cardButton()
                            .accessibilityIdentifier("discover.tmdb.\(feed).\(card.id)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #else
                moreHeading(title, identifier: "discover.more.tmdb.\(feed)") {
                    TMDBCatalogListView(feed: feed, title: title)
                }
                DiscoverRail(arrowCenter: 87) {
                    LazyHStack(alignment: .top, spacing: DiscoverLayout.spacing) {
                        ForEach(cards) { card in
                            RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: {
                                TMDBTile(card: card).frame(width: DiscoverLayout.posterWidth)
                            }
                            .tmdbCardButton()
                            .accessibilityIdentifier("discover.tmdb.\(feed).\(card.id)")
                        }
                    }.padding(.horizontal, DiscoverLayout.gutter)
                }
                #endif
            }
        }
    }

    /// Top Rated renders as two shelves: movies and TV, each with its own heading.
    private var rankingsShelves: some View {
        VStack(alignment: .leading, spacing: 32) {
            tmdbShelf(feed: "topMovies", title: L10n.text("Top Rated Movies"))
            tmdbShelf(feed: "topTelevision", title: L10n.text("Top Rated TV Shows"))
        }
    }

    /// The collections' people as a rail of round portraits. Tapping one opens their page.
    @ViewBuilder private var peopleShelf: some View {
        let people = model.collections?.people ?? []
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                #if os(tvOS)
                sectionHeading(DiscoverSection.people.title)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(DiscoverLayout.personWidth), spacing: 55, alignment: .top), count: 6), spacing: 66) {
                    ForEach(people) { person in
                        RouteLink { TMDBPersonView(personId: person.id) } label: { TMDBPersonCell(person: person) }
                            .cardButton()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #else
                sectionHeading(DiscoverSection.people.title)
                DiscoverRail {
                    LazyHStack(alignment: .top, spacing: DiscoverLayout.spacing) {
                        ForEach(people) { person in
                            RouteLink { TMDBPersonView(personId: person.id) } label: {
                                TMDBPersonCell(person: person)
                            }
                            .tmdbCardButton()
                            .accessibilityIdentifier("discover.tmdb.people.\(person.id)")
                        }
                    }.padding(.horizontal, DiscoverLayout.gutter)
                }
                #endif
            }
        }
    }

    /// A network or studio list as a rail of logos. Tapping one opens its catalog list.
    @ViewBuilder private func brandsShelf(brands: [TMDBBrand], title: String) -> some View {
        if !brands.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                #if os(tvOS)
                sectionHeading(title)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(DiscoverLayout.landscapeWidth), spacing: 55, alignment: .top), count: 6), spacing: 66) {
                    ForEach(brands) { brand in
                        RouteLink { TMDBCatalogListView(feed: brand.feed, title: brand.name) } label: { TMDBBrandCell(brand: brand) }
                            .cardButton()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #else
                sectionHeading(title)
                DiscoverRail {
                    LazyHStack(alignment: .top, spacing: DiscoverLayout.spacing) {
                        ForEach(brands) { brand in
                            RouteLink { TMDBCatalogListView(feed: brand.feed, title: brand.name) } label: {
                                TMDBBrandCell(brand: brand)
                            }
                            .tmdbCardButton()
                            .accessibilityIdentifier("discover.tmdb.brands.\(brand.feed)")
                        }
                    }.padding(.horizontal, DiscoverLayout.gutter)
                }
                #endif
            }
        }
    }

    #if !os(tvOS)
    /// A shelf's heading that opens its full list, as the TMDB shelves' do.
    private func moreHeading<Destination: View>(_ title: String, identifier: String,
                                                @ViewBuilder destination: @escaping @MainActor () -> Destination) -> some View {
        RouteLink(destination: destination) {
            HStack {
                Text(title).font(.system(size: DiscoverLayout.heading, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold))
            }.frame(height: DiscoverLayout.headingHeight, alignment: .top).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, DiscoverLayout.gutter)
        .accessibilityIdentifier(identifier)
    }
    #endif

    private func sectionHeading(_ title: String) -> some View {
        Text(title).font(.system(size: DiscoverLayout.heading, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: DiscoverLayout.headingHeight, alignment: .top)
            .padding(.horizontal, DiscoverLayout.gutter)
    }

    /// Douban's hot lists, captioned with Douban's score. A title opens its title page.
    private var doubanShelves: some View {
        VStack(alignment: .leading, spacing: 32) {
            ForEach(DoubanCatalog.Feed.allCases, id: \.self) { feed in
                let items = model.items[feed] ?? []
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        #if os(tvOS)
                        // No DiscoverTVNativeShelf in this tree: the grid, as before.
                        sectionHeading(feed.title)
                        LazyVGrid(columns: Self.gridColumns, spacing: Self.gridRowSpacing) {
                            ForEach(items) { item in
                                RouteLink { DoubanTitleView(item: item) } label: { DoubanTile(item: item) }
                                    .cardButton()
                                    .accessibilityIdentifier("discover.douban.\(feed.rawValue).\(item.id)")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #else
                        moreHeading(feed.title, identifier: "discover.more.douban.\(feed.rawValue)") {
                            DoubanListView(feed: feed, initial: items)
                        }
                        DiscoverRail(arrowCenter: 87) {
                            LazyHStack(alignment: .top, spacing: DiscoverLayout.spacing) {
                                ForEach(items) { item in
                                    RouteLink { DoubanTitleView(item: item) } label: {
                                        DoubanTile(item: item).frame(width: DiscoverLayout.posterWidth)
                                    }
                                    .tmdbCardButton()
                                    .accessibilityIdentifier("discover.douban.\(feed.rawValue).\(item.id)")
                                }
                            }.padding(.horizontal, DiscoverLayout.gutter)
                        }
                        #endif
                    }
                }
            }
        }
    }

    /// A Douban list's grid, as Discover's See All pages draw it.
    private static var gridColumns: [GridItem] {
        #if os(tvOS)
        Array(repeating: GridItem(.fixed(DiscoverLayout.posterWidth), spacing: 55, alignment: .top), count: 6)
        #else
        [GridItem(.adaptive(minimum: DiscoverLayout.posterWidth), spacing: DiscoverLayout.spacing, alignment: .leading)]
        #endif
    }
    private static var gridRowSpacing: CGFloat {
        #if os(tvOS)
        66
        #else
        22
        #endif
    }
}

/// Douban's five hot lists plus the TMDB shelves, loaded in parallel. Loaded lists stay while
/// a refresh runs, so the page does not flash empty.
@MainActor @Observable
final class DiscoverModel {
    private(set) var items: [DoubanCatalog.Feed: [DoubanCatalog.Item]] = [:]
    private(set) var failures: [DoubanCatalog.Feed: String] = [:]
    /// TMDB catalog feeds, keyed by feed name (`featured`, `trending`, …).
    private(set) var tmdb: [String: [TMDBCard]] = [:]
    /// People, networks and companies from `/v1/catalog/collections`.
    private(set) var collections: TMDBCollections?
    /// TMDB feed names (or `"collections"`) whose last load failed.
    private(set) var tmdbFailures: Set<String> = []
    private(set) var loading = false
    private(set) var loaded = false

    /// The catalog feeds behind the TMDB shelves.
    static let tmdbFeeds = ["featured", "trending", "nowPlaying", "onTheAir", "animation", "topMovies", "topTelevision"]

    /// True when every list on the page is empty (Douban and TMDB alike).
    var isEmpty: Bool {
        guard items.values.allSatisfy(\.isEmpty), tmdb.values.allSatisfy(\.isEmpty) else { return false }
        guard let collections else { return true }
        return collections.people.isEmpty && collections.networks.isEmpty && collections.companies.isEmpty
    }

    func load(feeds: [DoubanCatalog.Feed]? = nil, refresh: Bool = false) async {
        if loaded, !refresh, feeds == nil { return }
        let wanted = feeds ?? DoubanCatalog.Feed.allCases.filter { refresh || items[$0] == nil }
        let loadTMDB = refresh || tmdb.isEmpty || collections == nil
        guard !wanted.isEmpty || loadTMDB else { return }
        loading = true
        defer { loading = false }
        await withTaskGroup(of: (DoubanCatalog.Feed, [DoubanCatalog.Item]?).self) { group in
            for feed in wanted {
                group.addTask { (feed, try? await DoubanCatalog.items(feed)) }
            }
            for await (feed, result) in group {
                if let result {
                    items[feed] = result
                    failures[feed] = nil
                } else if items[feed] == nil {
                    failures[feed] = "load"
                }
            }
        }
        if loadTMDB {
            await withTaskGroup(of: (String, TMDBCatalogPage?).self) { group in
                for feed in Self.tmdbFeeds {
                    group.addTask { (feed, try? await TMDBClient().catalog(feed: feed)) }
                }
                for await (feed, page) in group {
                    if let page {
                        tmdb[feed] = page.items
                        tmdbFailures.remove(feed)
                    } else if tmdb[feed] == nil {
                        tmdbFailures.insert(feed)
                    }
                }
            }
            if let loadedCollections = try? await TMDBClient().collections() {
                collections = loadedCollections
                tmdbFailures.remove("collections")
            } else if collections == nil {
                tmdbFailures.insert("collections")
            }
        }
        loaded = true
    }
}

private enum DiscoverSection: String, CaseIterable, Identifiable {
    case hero, following, airingAnime, airingSeries, douban, nowPlaying, onTheAir, trending, collections, animation, people, networks, genres, rankings, companies
    var id: String { rawValue }
    /// The sections the page can render: Douban plus the TMDB-backed shelves and Browse
    /// by Genre. Following, the airing calendars and Featured Collections have no Worker
    /// endpoint yet, so Edit Layout hides them — no toggle there does nothing.
    var isAvailable: Bool {
        switch self {
        case .douban, .hero, .trending, .nowPlaying, .onTheAir, .animation, .rankings, .people, .networks, .companies, .genres:
            return true
        case .following, .airingAnime, .airingSeries, .collections:
            return false
        }
    }
    var title: String {
        switch self {
        case .hero: L10n.text("Featured Titles")
        case .following: L10n.text("Following Calendar")
        case .airingAnime: L10n.text("Anime Airing Today")
        case .airingSeries: L10n.text("Series Airing Today")
        case .douban: L10n.text("Douban Hot Lists")
        case .nowPlaying: L10n.text("In Theaters")
        case .onTheAir: L10n.text("On the Air")
        case .trending: L10n.text("Trending This Week")
        case .collections: L10n.text("Featured Collections")
        case .animation: L10n.text("Popular Animation")
        case .people: L10n.text("People")
        case .networks: L10n.text("Networks")
        case .genres: L10n.text("Browse by Genre")
        case .rankings: L10n.text("Top Rated Collections")
        case .companies: L10n.text("Film Studios")
        }
    }
}

/// A Douban title as Discover draws its covers, with the year and Douban's score under it.
private struct DoubanTile: View {
    let item: DoubanCatalog.Item
    var body: some View {
        #if os(tvOS)
        VStack(spacing: 5) {
            PosterImage(url: item.cover).frame(width: DiscoverLayout.posterWidth, height: DiscoverLayout.posterWidth * 1.5)
            VStack(spacing: 0) {
                Text(item.title).font(.system(size: DiscoverLayout.caption))
                Text(item.caption.isEmpty ? " " : item.caption).font(.system(size: DiscoverLayout.secondary, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            }.lineLimit(1).cardCaption()
        }.frame(width: DiscoverLayout.posterWidth)
        #else
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
                .overlay { PosterImage(url: item.cover) }
                .posterClip(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: DiscoverLayout.caption)).lineLimit(1)
                Text(item.caption).lineLimit(1)
                    .font(.system(size: DiscoverLayout.secondary, design: .rounded)).foregroundStyle(.primary.opacity(0.56))
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: DiscoverLayout.captionHeight)
        }
        .accessibilityElement(children: .combine)
        #endif
    }
}

/// A TMDB title as Discover draws its covers: the same frame as a Douban tile, with the year
/// and TMDB score under it.
private struct TMDBTile: View {
    let card: TMDBCard

    var body: some View {
        #if os(tvOS)
        VStack(spacing: 5) {
            PosterImage(url: card.poster).frame(width: DiscoverLayout.posterWidth, height: DiscoverLayout.posterWidth * 1.5)
            VStack(spacing: 0) {
                Text(card.name).font(.system(size: DiscoverLayout.caption))
                Text(caption.isEmpty ? " " : caption).font(.system(size: DiscoverLayout.secondary, weight: .medium)).foregroundStyle(.white.opacity(0.5))
            }.lineLimit(1).cardCaption()
        }.frame(width: DiscoverLayout.posterWidth)
        #else
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
                .overlay { PosterImage(url: card.poster) }
                .posterClip(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
            VStack(alignment: .leading, spacing: 1) {
                Text(card.name).font(.system(size: DiscoverLayout.caption)).lineLimit(1)
                Text(caption).lineLimit(1)
                    .font(.system(size: DiscoverLayout.secondary, design: .rounded)).foregroundStyle(.primary.opacity(0.56))
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: DiscoverLayout.captionHeight)
        }
        .accessibilityElement(children: .combine)
        #endif
    }

    private var caption: String {
        var parts: [String] = []
        if let year = card.year { parts.append(String(year)) }
        if let rating = card.rating { parts.append("TMDB " + String(format: "%.1f", rating)) }
        return parts.joined(separator: " · ")
    }
}

/// One person in the People shelf: round portrait, name under it.
private struct TMDBPersonCell: View {
    let person: TMDBPersonCard

    var body: some View {
        VStack(spacing: 5) {
            PosterImage(url: person.profile)
                .frame(width: DiscoverLayout.personWidth, height: DiscoverLayout.personWidth)
                .clipShape(.circle)
            Text(person.name)
                .font(.system(size: DiscoverLayout.caption))
                .lineLimit(1)
                .frame(width: DiscoverLayout.personWidth)
        }
        .frame(width: DiscoverLayout.personWidth)
        .accessibilityElement(children: .combine)
    }
}

/// One network or studio in its shelf: logo, name under it.
private struct TMDBBrandCell: View {
    let brand: TMDBBrand

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterImage(url: brand.logo, symbol: "building.2")
                .frame(width: DiscoverLayout.landscapeWidth, height: DiscoverLayout.landscapeWidth * 9 / 16)
                .posterClip(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
            Text(brand.name)
                .font(.system(size: DiscoverLayout.caption))
                .lineLimit(1)
                .frame(width: DiscoverLayout.landscapeWidth, alignment: .leading)
                .padding(.top, 6)
        }
        .frame(width: DiscoverLayout.landscapeWidth)
        .accessibilityElement(children: .combine)
    }
}

private extension DoubanCatalog.Item {
    var caption: String {
        [year.map(String.init), rating.map { L10n.text("Douban") + " " + $0.formatted(.number.precision(.fractionLength(1))) }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// A whole Douban list, as Discover's See All pages: Douban's lists run to a few hundred titles, 30 at a time.
private struct DoubanListView: View {
    let feed: DoubanCatalog.Feed
    @State private var items: [DoubanCatalog.Item]
    @State private var loading = false
    @State private var failed = false
    @State private var ended = false
    init(feed: DoubanCatalog.Feed, initial: [DoubanCatalog.Item]) {
        self.feed = feed
        _items = State(initialValue: initial)
    }
    var body: some View {
        ScrollView {
            #if os(tvOS)
            Text(feed.title).font(.system(size: 52, weight: .semibold)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                .frame(maxWidth: .infinity).padding(.top, 60)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(DiscoverLayout.posterWidth), spacing: 55, alignment: .top), count: 6), spacing: 66) {
                cells
            }.padding(.top, 54)
            #else
            LazyVGrid(columns: [GridItem(.adaptive(minimum: DiscoverLayout.posterWidth), spacing: DiscoverLayout.spacing)], alignment: .leading, spacing: 22) {
                cells
            }.padding(DiscoverLayout.gutter)
            #endif
            if failed {
                Button(L10n.text("Try Again")) { Task { await loadMore() } }.padding()
            } else if loading {
                ProgressView().padding()
            }
        }
        #if os(tvOS)
        .scrollClipDisabled()
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        #else
        .navigationTitle(feed.title)
        #endif
        .background { DiscoverCanvas(poster: items.first?.cover) }
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .task { if items.isEmpty { await loadMore() } }
    }
    private var cells: some View {
        ForEach(items) { item in
            RouteLink { DoubanTitleView(item: item) } label: {
                #if os(tvOS)
                DoubanTile(item: item)
                #else
                DoubanTile(item: item).frame(maxWidth: .infinity)
                #endif
            }
            #if os(tvOS)
            .cardButton()
            #else
            .tmdbCardButton()
            #endif
            .accessibilityIdentifier("discover.douban.list.\(item.id)")
            .task { if item.id == items.last?.id { await loadMore() } }
        }
    }
    private func loadMore() async {
        guard !loading, !ended else { return }
        loading = true; failed = false
        defer { loading = false }
        do {
            let page = try await DoubanCatalog.items(feed, start: items.count)
            guard !Task.isCancelled else { return }
            var seen = Set(items.map(\.id))
            let fresh = page.filter { seen.insert($0.id).inserted }
            items += fresh
            ended = fresh.isEmpty
        } catch { if !Task.isCancelled { failed = true } }
    }
}

/// A Douban title opens its title page, which searches the viewer's sources for it.
/// (Yingxia opens the TMDB title it matches first, and keeps Douban's card when there is none;
/// the TMDB match needs the Worker, so the title page itself is the destination until then.)
private struct DoubanTitleView: View {
    let item: DoubanCatalog.Item
    var body: some View { DiscoverDetailView(item: item) }
}

/// Search Sources (Add Subscription without one) as the detail page draws it: a white capsule, or the TV's
/// action button. Kept for the airing calendar's fallback card, which uses it the same way (not yet ported).
struct DiscoverFindSourcesButton: View {
    @Environment(Store.self) private var store
    let title: String
    var body: some View {
        Button {
            if store.subscription == nil { store.section = .settings } else { store.searchVideos(title) }
        } label: {
            Label(L10n.text(store.subscription == nil ? "Add Subscription" : "Search Sources"), systemImage: "magnifyingglass")
                #if os(tvOS)
                .frame(width: 380)
                #else
                .font(.system(size: 15, weight: .semibold)).frame(width: 260).frame(height: 50)
                .foregroundStyle(Color.black).background(Color.white, in: Capsule()).contentShape(Capsule())
                #endif
        }
        #if os(tvOS)
        .buttonStyle(DiscoverTVActionStyle(height: 86, font: 30))
        #else
        .buttonStyle(.plain)
        #endif
    }
}

struct DiscoverCanvas: View {
    let poster: URL?
    @State private var paint: DiscoverPaint?
    var body: some View {
        (paint?.color ?? Color(white: 0.06))
            .overlay(.black.opacity(0.4)).discoverFullBleed()
            .task(id: poster) {
                guard let poster else { return }
                let value = await DiscoverPainter.shared.paint(poster)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.4)) { paint = value }
            }
    }
}

extension View {
    /// A card button for Discover's tiles: plain on iPhone, iPad and Mac, the focus plate on Apple TV.
    @ViewBuilder func tmdbCardButton() -> some View {
        #if os(tvOS)
        cardButton()
        #else
        buttonStyle(.plain)
        #endif
    }

    /// A sheet's size on the Mac; a plain sheet elsewhere.
    func discoverSheetSize(width: CGFloat, height: CGFloat) -> some View {
        #if os(macOS)
        frame(minWidth: width * 0.8, idealWidth: width, minHeight: height * 0.8, idealHeight: height)
        #else
        self
        #endif
    }
}

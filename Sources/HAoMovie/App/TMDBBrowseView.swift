import SwiftUI

/// Browse TMDB by filters, backed by `GET /v1/catalog/search?mode=discover`:
/// kind, genres, year decade, region, language, minimum rating, sort. Every
/// filter is a real Worker parameter (see `TMDBCatalogQuery`); nothing here
/// filters client-side after the fact. Genre names come from `TMDBGenres` —
/// the Worker validates genre ids but has no genre-names endpoint.
struct TMDBBrowseView: View {
    @State private var model: TMDBBrowseModel

    init(kind: String = "movie", genre: Int? = nil) {
        _model = State(initialValue: TMDBBrowseModel(kind: kind, genre: genre))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                kindPicker
                genreChips
                filterMenus
                results
            }
            .padding(.horizontal, DiscoverLayout.gutter)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .screenBackdrop()
        .navigationTitle(L10n.text("Browse"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.query) { await model.load() }
    }

    private var kindPicker: some View {
        Picker(L10n.text("Browse"), selection: Binding(get: { model.kind }, set: { model.setKind($0) })) {
            Text(L10n.text("Movies")).tag("movie")
            Text(L10n.text("Catalog Series")).tag("tv")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("browse.kind")
    }

    private var genreChips: some View {
        ChipRow {
            HStack(spacing: 8) {
                ForEach(TMDBGenres.genres(for: model.kind)) { genre in
                    Chip(title: genre.localizedName, selected: model.genreIDs.contains(genre.id)) {
                        model.toggleGenre(genre.id)
                    }
                }
            }.padding(.vertical, 4)
        }.tvFocusSection()
    }

    private var filterMenus: some View {
        // One scrollable row: five menus never fit a phone's width side by side.
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                filterMenu(title: L10n.text("Year"), value: model.era.title) {
                    ForEach(TMDBBrowseModel.Era.allCases, id: \.self) { era in
                        menuOption(era.title, value: era, selection: $model.era)
                    }
                }
                filterMenu(title: L10n.text("Region"), value: model.region.map(TMDBBrowseModel.regionName) ?? L10n.text("Any")) {
                    menuOption(L10n.text("Any"), value: nil as String?, selection: $model.region)
                    ForEach(TMDBBrowseModel.regions, id: \.self) { code in
                        menuOption(TMDBBrowseModel.regionName(for: code), value: code as String?, selection: $model.region)
                    }
                }
                filterMenu(title: L10n.text("Language"), value: model.language.map(TMDBBrowseModel.languageName) ?? L10n.text("Any")) {
                    menuOption(L10n.text("Any"), value: nil as String?, selection: $model.language)
                    ForEach(TMDBBrowseModel.languages, id: \.self) { code in
                        menuOption(TMDBBrowseModel.languageName(for: code), value: code as String?, selection: $model.language)
                    }
                }
                filterMenu(title: L10n.text("Minimum Rating"), value: model.minRating.map { "\($0)+" } ?? L10n.text("Any")) {
                    menuOption(L10n.text("Any"), value: nil as Int?, selection: $model.minRating)
                    ForEach([9, 8, 7, 6, 5], id: \.self) { value in
                        menuOption("\(value)+", value: value as Int?, selection: $model.minRating)
                    }
                }
                filterMenu(title: L10n.text("Sort"), value: model.sort.title) {
                    ForEach(TMDBBrowseModel.Sort.allCases, id: \.self) { sort in
                        menuOption(sort.title, value: sort, selection: $model.sort)
                    }
                }
            }
        }.scrollIndicators(.hidden)
    }

    private func filterMenu<Content: View>(title: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(.secondary)
                Text(value).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.horizontal, 12).frame(height: 34)
            .glassSurface(.regular, in: Capsule())
        }
    }

    private func menuOption<T: Equatable>(_ title: String, value: T, selection: Binding<T>) -> some View {
        Button {
            selection.wrappedValue = value
        } label: {
            HStack {
                Text(title)
                if selection.wrappedValue == value { Image(systemName: "checkmark") }
            }
        }
    }

    @ViewBuilder private var results: some View {
        if model.cards.isEmpty, model.loading {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                .accessibilityLabel(L10n.text("Loading…"))
        } else if model.cards.isEmpty, model.failed {
            VStack(spacing: 12) {
                Text(L10n.text("Search couldn't load. Please try again."))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button(L10n.text("Retry")) { Task { await model.load() } }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity).padding(.top, 40)
        } else if model.cards.isEmpty {
            Text(L10n.text("No titles match these filters."))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 160), spacing: 12, alignment: .top)], spacing: 20) {
                ForEach(model.cards) { card in
                    RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PosterImage(url: card.poster)
                                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                .clipShape(.rect(cornerRadius: Layout.cardRadius))
                            Text(card.name).font(.subheadline).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let year = card.year {
                                Text(String(year)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("browse.card.\(card.id)")
                }
            }
            if model.page < model.totalPages {
                Button { Task { await model.loadMore() } } label: {
                    if model.loading { ProgressView() } else { Text(L10n.text("Load More")) }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .disabled(model.loading)
            }
        }
    }
}

/// The browse filters and their loading, kept out of the view so the query
/// building is unit-testable.
@MainActor @Observable final class TMDBBrowseModel {
    enum Era: String, CaseIterable {
        case any, twenties, tens, noughties, nineties, eighties, earlier
        /// The Worker's `from`/`to` years for this decade, or nil where open.
        var range: (from: Int?, to: Int?) {
            switch self {
            case .any: (nil, nil)
            case .twenties: (2020, nil)
            case .tens: (2010, 2019)
            case .noughties: (2000, 2009)
            case .nineties: (1990, 1999)
            case .eighties: (1980, 1989)
            case .earlier: (nil, 1979)
            }
        }
        var title: String {
            switch self {
            case .any: L10n.text("Any")
            case .twenties: L10n.text("2020s")
            case .tens: L10n.text("2010s")
            case .noughties: L10n.text("2000s")
            case .nineties: L10n.text("1990s")
            case .eighties: L10n.text("1980s")
            case .earlier: L10n.text("Before 1980")
            }
        }
    }

    enum Sort: String, CaseIterable {
        case popularity, rating, newest, oldest, mostVotes
        var value: String {
            switch self {
            case .popularity: "popularity.desc"
            case .rating: "vote_average.desc"
            case .newest: "date.desc"
            case .oldest: "date.asc"
            case .mostVotes: "vote_count.desc"
            }
        }
        var title: String {
            switch self {
            case .popularity: L10n.text("Most Popular")
            case .rating: L10n.text("Top Rated")
            case .newest: L10n.text("Newest")
            case .oldest: L10n.text("Oldest")
            case .mostVotes: L10n.text("Most Votes")
            }
        }
    }

    /// The Worker's validated regions (`catalog-search.ts`).
    static let regions = ["CN", "HK", "TW", "US", "GB", "JP", "KR", "FR", "DE", "IN", "TH"]
    /// The Worker's validated languages (`catalog-search.ts`).
    static let languages = ["zh", "en", "ja", "ko", "fr", "de", "es", "it", "hi", "th"]

    /// The system's own region name, so no strings file carries eleven country names.
    static func regionName(for code: String) -> String {
        Locale.autoupdatingCurrent.localizedString(forRegionCode: code) ?? code
    }

    /// The system's own language name.
    static func languageName(for code: String) -> String {
        Locale.autoupdatingCurrent.localizedString(forLanguageCode: code) ?? code
    }

    var kind = "movie" {
        // Switching kind drops the genres, whichever way kind is set: the movie
        // and TV genre sets differ, so a kept selection would be meaningless.
        // (didSet does not fire in init, so the init genre survives.)
        didSet { if oldValue != kind { genreIDs.removeAll() } }
    }
    var genreIDs: Set<Int> = []
    var era: Era = .any
    var region: String?
    var language: String?
    var minRating: Int?
    var sort: Sort = .popularity
    private(set) var cards: [TMDBCard] = []
    private(set) var page = 0
    private(set) var totalPages = 1
    private(set) var loading = false
    private(set) var failed = false

    init(kind: String = "movie", genre: Int? = nil) {
        self.kind = kind == "tv" ? "tv" : "movie"
        if let genre { genreIDs = [genre] }
    }

    /// Switching kind drops the genres: the movie and TV genre sets differ.
    func setKind(_ kind: String) {
        guard kind != self.kind else { return }
        self.kind = kind
        genreIDs.removeAll()
    }

    /// At most 8 genres: the Worker rejects more with 400 (`ids()` in
    /// `worker-tmdb/src/catalog-search.ts`), which would turn the whole page
    /// into a retry screen. A 9th tap is ignored until a slot frees up.
    func toggleGenre(_ id: Int) {
        if genreIDs.contains(id) { genreIDs.remove(id) } else if genreIDs.count < 8 { genreIDs.insert(id) }
    }

    /// The Worker's query for these filters. Genre ids are sorted, so the same
    /// selection always builds the same query.
    var query: TMDBCatalogQuery {
        var query = TMDBCatalogQuery(mode: "discover")
        query.kind = kind
        if !genreIDs.isEmpty { query.genres = genreIDs.sorted().map(String.init).joined(separator: ",") }
        let range = era.range
        if let from = range.from { query.from = String(from) }
        if let to = range.to { query.to = String(to) }
        query.region = region
        query.originalLanguage = language
        if let minRating { query.rating = minRating }
        query.sort = sort.value
        return query
    }

    func load() async {
        page = 0
        totalPages = 1
        cards = []
        await loadMore()
    }

    func loadMore() async {
        guard !loading, page < totalPages else { return }
        loading = true
        failed = false
        defer { loading = false }
        var next = query
        next.page = page + 1
        do {
            let result = try await TMDBClient().catalogSearch(next)
            guard !Task.isCancelled else { return }
            cards += result.items
            page = result.page
            totalPages = result.totalPages
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

import SwiftUI

/// TMDB title search: `GET /v1/catalog/search?mode=search` (titles and people).
/// Search runs on submit only — never per keystroke, so the Worker's
/// 60/120-per-minute limits are never hit by typing. Hot searches come from
/// `SearchSuggestions.trending()`; when that feed fails the chips simply
/// disappear — no fake data, no error. This page is not gated on a
/// subscription: TMDB metadata needs none.
///
/// Pick-a-title mode: when `onPick` is set, tapping a title calls it instead
/// of opening the detail page, and the People segment is hidden (a person is
/// not a title to link).
struct TMDBSearchView: View {
    /// Called with the picked title in pick-a-title mode; nil opens details.
    var onPick: ((TMDBCard) -> Void)? = nil

    @State private var query = ""
    @State private var kind: SearchKind = .movie
    @State private var cards: [TMDBCard] = []
    @State private var people: [TMDBPersonCard] = []
    @State private var page = 0
    @State private var totalPages = 1
    @State private var hotSearches: [String] = []
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var hasSearched = false
    @State private var loadError: TMDBClientError?

    enum SearchKind: String, CaseIterable {
        case movie, tv, person

        var title: String {
            switch self {
            case .movie: return L10n.text("Movie")
            case .tv: return L10n.text("TV Series")
            case .person: return L10n.text("People")
            }
        }
    }

    /// Segments to offer: titles only while picking (a person cannot be linked).
    private var kinds: [SearchKind] { onPick == nil ? SearchKind.allCases : [.movie, .tv] }

    var body: some View {
        List {
            Section {
                Picker("", selection: $kind) {
                    ForEach(kinds, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                .onChange(of: kind) {
                    guard hasSearched, !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    Task { await runSearch() }
                }
            }
            if !hasSearched {
                hotSearchesSection
            }
            if isSearching {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            } else if let loadError {
                VStack(spacing: 16) {
                    Text(loadError.localizedDescription)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button(L10n.text("Retry")) { Task { await runSearch() } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            } else if hasSearched {
                if kind == .person {
                    ForEach(people) { person in
                        RouteLink { TMDBPersonView(personId: person.id) } label: {
                            personRow(person)
                        }
                    }
                } else {
                    ForEach(cards) { card in
                        if let onPick {
                            Button { onPick(card) } label: { cardRow(card) }
                                .buttonStyle(.plain)
                        } else {
                            RouteLink { TMDBDetailView(type: card.mediaType, id: card.id) } label: {
                                cardRow(card)
                            }
                        }
                    }
                }
                if page < totalPages, !cards.isEmpty || !people.isEmpty {
                    Button { Task { await loadMore() } } label: {
                        if isLoadingMore { ProgressView() } else { Text(L10n.text("Load More")) }
                    }
                    .disabled(isLoadingMore)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowSeparator(.hidden)
                }
                if cards.isEmpty && people.isEmpty {
                    Text(L10n.text("No Results"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(L10n.text("Search TMDB"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: L10n.text("Search movies and TV shows"))
        .onSubmit(of: .search) { Task { await runSearch() } }
        .task { hotSearches = await SearchSuggestions.trending() }
    }

    private var hotSearchesSection: some View {
        Section {
            if hotSearches.isEmpty {
                EmptyView()
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(hotSearches, id: \.self) { title in
                        Button(title) {
                            query = title
                            Task { await runSearch() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .listRowSeparator(.hidden)
            }
        } header: {
            if !hotSearches.isEmpty {
                Text(L10n.text("Trending Searches"))
            }
        }
    }

    private func runSearch() async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        page = 0
        totalPages = 1
        cards = []
        people = []
        await loadMore()
    }

    /// The next page, like `TMDBBrowseModel.loadMore`: titles append, and the
    /// People segment appends too (`/search/person` is paginated — `people`
    /// is empty for the title kinds, so appending it is a no-op there). A
    /// later page failing keeps the earlier results and leaves Load More
    /// tappable; only a first page failing shows the retry screen.
    private func loadMore() async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !isSearching, !isLoadingMore, page < totalPages else { return }
        let firstPage = page == 0
        if firstPage { isSearching = true } else { isLoadingMore = true }
        loadError = nil
        hasSearched = true
        do {
            var search = searchQuery(keyword)
            search.page = page + 1
            let result = try await TMDBClient().catalogSearch(search)
            cards += result.items
            people += result.people
            page = result.page
            totalPages = result.totalPages
        } catch let error as TMDBClientError {
            if firstPage {
                loadError = error
                cards = []
                people = []
            }
        } catch {
            if firstPage {
                loadError = .network(error.localizedDescription)
                cards = []
                people = []
            }
        }
        isSearching = false
        isLoadingMore = false
    }

    private func searchQuery(_ keyword: String) -> TMDBCatalogQuery {
        var query = TMDBCatalogQuery(mode: "search")
        query.q = keyword
        switch kind {
        case .movie: query.kind = TMDBMediaType.movie.rawValue
        case .tv: query.kind = TMDBMediaType.tv.rawValue
        case .person: query.kind = "person"
        }
        return query
    }

    private func cardRow(_ card: TMDBCard) -> some View {
        HStack(spacing: 12) {
            PosterImage(url: card.poster)
                .frame(width: 54, height: 81)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(card.name)
                    .font(.subheadline)
                    .lineLimit(2)
                Text(cardMeta(card))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

    private func personRow(_ person: TMDBPersonCard) -> some View {
        HStack(spacing: 12) {
            PosterImage(url: person.profile)
                .frame(width: 54, height: 54)
                .clipShape(.circle)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.name)
                    .font(.subheadline)
                if let first = person.works.first {
                    Text(first.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

/// Wraps chips onto as many lines as needed.
private struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal: proposal, subviews: subviews)
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) {
        let rows = arrange(proposal: proposal, subviews: subviews)
        var y = bounds.minY
        var index = 0
        for row in rows {
            var x = bounds.minX
            for size in row.sizes {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
                index += 1
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var sizes: [CGSize] = []
        var width: CGFloat { sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0)) }
        var height: CGFloat { sizes.map(\.height).max() ?? 0 }
        var spacing: CGFloat
    }

    private func arrange(proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews) -> [Row] {
        let maxWidth = proposal.width ?? .infinity
        var rows: [Row] = [Row(spacing: spacing)]
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rows.last!.width + (rows.last!.sizes.isEmpty ? 0 : spacing) + size.width > maxWidth,
               !rows.last!.sizes.isEmpty {
                rows.append(Row(spacing: spacing))
            }
            rows[rows.count - 1].sizes.append(size)
        }
        return rows
    }
}

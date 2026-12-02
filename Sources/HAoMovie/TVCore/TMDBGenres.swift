import Foundation

/// TMDB's genre id → name tables. The Worker validates genre ids in
/// `worker-tmdb/src/catalog-search.ts` (`movieGenres` / `tvGenres`) but has no
/// genre-names endpoint, so the app carries the table: TMDB's genre ids and
/// names are stable public reference data, and the names localize through
/// `L10n` like every other string. The tests pin the tables to the Worker's
/// validated sets, so a TMDB id the Worker rejects cannot appear here.
public enum TMDBGenres {
    public struct Genre: Sendable, Hashable, Identifiable {
        public let id: Int
        /// The English name, also the `L10n` key.
        public let name: String
        public var localizedName: String { L10n.text(name) }
    }

    /// Movie genres, in TMDB's own order.
    public static let movie: [Genre] = [
        Genre(id: 28, name: "Action"),
        Genre(id: 12, name: "Adventure"),
        Genre(id: 16, name: "Animation"),
        Genre(id: 35, name: "Comedy"),
        Genre(id: 80, name: "Crime"),
        Genre(id: 99, name: "Documentary"),
        Genre(id: 18, name: "Drama"),
        Genre(id: 10751, name: "Family"),
        Genre(id: 14, name: "Fantasy"),
        Genre(id: 36, name: "History"),
        Genre(id: 27, name: "Horror"),
        Genre(id: 10402, name: "Music"),
        Genre(id: 9648, name: "Mystery"),
        Genre(id: 10749, name: "Romance"),
        Genre(id: 878, name: "Science Fiction"),
        Genre(id: 10770, name: "TV Movie"),
        Genre(id: 53, name: "Thriller"),
        Genre(id: 10752, name: "War"),
        Genre(id: 37, name: "Western"),
    ]

    /// TV genres, in TMDB's own order.
    public static let tv: [Genre] = [
        Genre(id: 10759, name: "Action & Adventure"),
        Genre(id: 16, name: "Animation"),
        Genre(id: 35, name: "Comedy"),
        Genre(id: 80, name: "Crime"),
        Genre(id: 99, name: "Documentary"),
        Genre(id: 18, name: "Drama"),
        Genre(id: 10751, name: "Family"),
        Genre(id: 10762, name: "Kids"),
        Genre(id: 9648, name: "Mystery"),
        Genre(id: 10763, name: "News"),
        Genre(id: 10764, name: "Reality"),
        Genre(id: 10765, name: "Sci-Fi & Fantasy"),
        Genre(id: 10766, name: "Soap"),
        Genre(id: 10767, name: "Talk"),
        Genre(id: 10768, name: "War & Politics"),
        Genre(id: 37, name: "Western"),
    ]

    /// The genres for a `TMDBCatalogQuery` kind (`"movie"` or `"tv"`).
    /// Anything else is not a kind: empty, not the movie list — a caller
    /// passing garbage must not silently get movie genres.
    public static func genres(for kind: String) -> [Genre] {
        switch kind {
        case "movie": movie
        case "tv": tv
        default: []
        }
    }

    /// A genre's localized name, or nil when the id is not a genre of this kind.
    public static func name(for id: Int, kind: String) -> String? {
        genres(for: kind).first { $0.id == id }?.localizedName
    }
}

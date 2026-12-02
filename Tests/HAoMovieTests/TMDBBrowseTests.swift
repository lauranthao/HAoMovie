import XCTest
@testable import HAoMovie

/// Phase 4: the Browse page's genre tables and query building. The genre tables
/// are pinned to the Worker's validated sets (`worker-tmdb/src/catalog-search.ts`,
/// `movieGenres` / `tvGenres`); the Worker rejects any id outside them.
@MainActor
final class TMDBBrowseTests: XCTestCase {

    // MARK: - Genre tables

    func testMovieGenresMatchWorkerSet() {
        XCTAssertEqual(TMDBGenres.movie.count, 19)
        XCTAssertEqual(TMDBGenres.movie.map(\.id),
                       [28, 12, 16, 35, 80, 99, 18, 10751, 14, 36, 27, 10402, 9648, 10749, 878, 10770, 53, 10752, 37])
    }

    func testTVGenresMatchWorkerSet() {
        XCTAssertEqual(TMDBGenres.tv.count, 16)
        XCTAssertEqual(TMDBGenres.tv.map(\.id),
                       [10759, 16, 35, 80, 99, 18, 10751, 10762, 9648, 10763, 10764, 10765, 10766, 10767, 10768, 37])
    }

    func testGenreNamesArePresent() {
        for genre in TMDBGenres.movie + TMDBGenres.tv {
            XCTAssertFalse(genre.localizedName.isEmpty, "genre \(genre.id) has no name")
        }
    }

    func testGenresForUnknownKindIsEmpty() {
        XCTAssertTrue(TMDBGenres.genres(for: "podcast").isEmpty)
    }

    // MARK: - Query building

    func testQueryJoinsGenresSorted() {
        let model = TMDBBrowseModel(kind: "movie")
        model.genreIDs = [53, 28, 35]
        XCTAssertEqual(model.query.genres, "28,35,53")
        XCTAssertEqual(model.query.mode, "discover")
        XCTAssertEqual(model.query.kind, "movie")
    }

    func testQueryEraRanges() {
        let model = TMDBBrowseModel(kind: "movie")
        model.era = .twenties
        XCTAssertEqual(model.query.from, "2020")
        XCTAssertNil(model.query.to)
        model.era = .eighties
        XCTAssertEqual(model.query.from, "1980")
        XCTAssertEqual(model.query.to, "1989")
        model.era = .earlier
        XCTAssertNil(model.query.from)
        XCTAssertEqual(model.query.to, "1979")
        model.era = .any
        XCTAssertNil(model.query.from)
        XCTAssertNil(model.query.to)
    }

    func testQueryRatingIsAnInteger() {
        let model = TMDBBrowseModel(kind: "movie")
        model.minRating = 7
        XCTAssertEqual(model.query.rating, 7)
        XCTAssertTrue(model.query.queryItems.contains { $0.name == "rating" && $0.value == "7" })
    }

    func testQuerySortValues() {
        let model = TMDBBrowseModel(kind: "movie")
        model.sort = .rating
        XCTAssertEqual(model.query.sort, "vote_average.desc")
        model.sort = .oldest
        XCTAssertEqual(model.query.sort, "date.asc")
        model.sort = .mostVotes
        XCTAssertEqual(model.query.sort, "vote_count.desc")
    }

    func testKindSwitchClearsGenres() {
        let model = TMDBBrowseModel(kind: "movie", genre: 28)
        XCTAssertEqual(model.genreIDs, [28])
        model.kind = "tv"
        XCTAssertTrue(model.genreIDs.isEmpty)
    }

    /// The Worker rejects more than 8 genre ids with 400, so the 9th toggle
    /// is ignored until a slot frees up.
    func testToggleGenreCapsAtEight() {
        let model = TMDBBrowseModel(kind: "movie")
        for id in [28, 12, 16, 35, 80, 99, 18, 10751, 14] { model.toggleGenre(id) }
        XCTAssertEqual(model.genreIDs.count, 8)
        XCTAssertFalse(model.genreIDs.contains(14))
        model.toggleGenre(28)
        XCTAssertFalse(model.genreIDs.contains(28))
        model.toggleGenre(14)
        XCTAssertTrue(model.genreIDs.contains(14))
        XCTAssertEqual(model.genreIDs.count, 8)
    }

    func testCatalogQueryEquality() {
        var first = TMDBCatalogQuery(mode: "discover")
        first.kind = "movie"; first.rating = 7
        var second = TMDBCatalogQuery(mode: "discover")
        second.kind = "movie"; second.rating = 7
        XCTAssertEqual(first, second)
        second.rating = 8
        XCTAssertNotEqual(first, second)
    }
}

import Foundation
import XCTest
@testable import HAoMovie

/// Tests for `ProgramGuide` (Sources/HAoMovie/TVCore/ProgramGuide.swift):
/// plain, gzip-compressed and ZIP-packed XMLTV guides, plus XMLTV date
/// offsets and DIYP China-time handling. Fixtures are real bytes (a gzip
/// member and a ZIP made with Python's gzip/zipfile), embedded as base64 —
/// no network, no real subscription.
final class ProgramGuideTests: XCTestCase {

    // The same guide in three packagings: plain XML, gzip, ZIP with epg.xml.
    private let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
        <channel id="cctv1"><display-name>CCTV-1 综合</display-name></channel>
        <channel id="hunan"><display-name>湖南卫视</display-name></channel>
        <programme start="20261114000000 +0800" stop="20261114003000 +0800" channel="cctv1"><title>新闻联播</title></programme>
        <programme start="20261114003000 +0800" stop="20261114010000 +0800" channel="cctv1"><title>焦点访谈</title></programme>
        <programme start="20261114000000 +0800" stop="20261114010000 +0800" channel="hunan"><title>快乐大本营</title></programme>
        </tv>
        """

    /// gzip of `xml` (Python gzip.compress, mtime 0).
    private let gzippedBase64 = "H4sIAAAAAAACA7Oxr8jNUShLLSrOzM+zVTLUM1BSSM1Lzk/JzEu3VQoNcdO1ULK347IpKQMSyRmJeXmpOQqZKbZKycklZYZKdjYpmcUFOYmVunmJual2zs4hYbqGCs9373k6ocNGH0XORh+qHc2gjNK8xDx0g57tnPa0d/rT3tUvlrfhMaegKD+9KDE3N1WhuCSxqMRWycjAyMzQ0NDEAAwUtA0sDIAeKi7JL0CWM0aSgxqG8FBJZkkO0AHTNrycvvtF45Rnk9ba6EPEbPTh9uG32xi33YYGhO1+3rLsedPOF+v2v9jQQbLdBqTaDQt/iD1P969+snPC0yXLn81Z82LCUuzW64NSAwBDEvzvOgIAAA=="

    /// gzip of `xml` with an FNAME field in the header.
    private let gzippedNamedBase64 = "H4sICAAAAAAA/2VwZy54bWwAs7GvyM1RKEstKs7Mz7NVMtQzUFJIzUvOT8nMS7dVCg1x07VQsrfjsikpAxLJGYl5eak5CpkptkrJySVlhkp2NimZxQU5iZW6eYm5qXbOziFhuoYKz3fveTqhw0YfRc5GH6odzaCM0rzEPHSDnu2c9rR3+tPe1S+Wt+Exp6AoP70oMTc3VaG4JLGoxFbJyMDIzNDQ0MQADBS0DSwMgB4qLskvQJYzRpKDGobwUElmSQ7QAdM2vJy++0XjlGeT1troQ8Rs9OH24bfbGLfdhgaE7X7esux5084X6/a/2NBBst0GpNoNC3+IPU/3r36yc8LTJcufzVnzYsJS7Nbrg1IDAEMS/O86AgAA"

    /// ZIP (DEFLATE) holding `epg.xml` plus an unrelated readme.txt.
    private let zippedBase64 = "UEsDBBQAAAAIAEFBgl1DEvzvAQEAADoCAAAHAAAAZXBnLnhtbLOxr8jNUShLLSrOzM+zVTLUM1BSSM1Lzk/JzEu3VQoNcdO1ULK347IpKQMSyRmJeXmpOQqZKbZKycklZYZKdjYpmcUFOYmVunmJual2zs4hYbqGCs9373k6ocNGH0XORh+qHc2gjNK8xDx0g57tnPa0d/rT3tUvlrfhMaegKD+9KDE3N1WhuCSxqMRWycjAyMzQ0NDEAAwUtA0sDIAeKi7JL0CWM0aSgxqG8FBJZkkO0AHTNrycvvtF45Rnk9ba6EPEbPTh9uG32xi33YYGhO1+3rLsedPOF+v2v9jQQbLdePyN3W5Y+EPsebp/9ZOdE54uWf5szpoXE5Zit14flBoAUEsDBBQAAAAIAEFBgl3v0SE7DQAAAAsAAAAKAAAAcmVhZG1lLnR4dMvLL1FIVEgvzUxJBQBQSwECFAMUAAAACABBQYJdQxL87wEBAAA6AgAABwAAAAAAAAAAAAAAgAEAAAAAZXBnLnhtbFBLAQIUAxQAAAAIAEFBgl3v0SE7DQAAAAsAAAAKAAAAAAAAAAAAAACAASYBAAByZWFkbWUudHh0UEsFBgAAAAACAAIAbQAAAFsBAAAAAA=="

    /// ZIP holding only a readme.txt (no XML inside).
    private let zippedNoXMLBase64 = "UEsDBBQAAAAIAAFBgl2T2cExDgAAAAwAAAAKAAAAcmVhZG1lLnR4dMvLL8nIzEtXyEgtSgUAUEsBAhQDFAAAAAgAAUGCXZPZwTEOAAAADAAAAAoAAAAAAAAAAAAAAIABAAAAAHJlYWRtZS50eHRQSwUGAAAAAAEAAQA4AAAANgAAAAAA"

    /// 2026-11-14 00:00 +0800 == 2026-11-13 16:00 UTC.
    private let midnight = Date(timeIntervalSince1970: 1_794_585_600)
    private var window: (from: Date, to: Date) {
        (Date(timeIntervalSince1970: 1_794_528_000), Date(timeIntervalSince1970: 1_794_700_800))
    }

    private func channel(_ name: String) -> Channel {
        Channel(name: name, url: URL(string: "https://example.invalid/live.m3u8")!)
    }

    private func checkProgrammes(_ guide: ProgramGuide) {
        XCTAssertFalse(guide.isEmpty)
        let cctv = guide.schedule(for: channel("CCTV-1 综合"))
        XCTAssertEqual(cctv?.count, 2)
        XCTAssertEqual(cctv?[0].title, "新闻联播")
        XCTAssertEqual(cctv?[0].start, midnight)
        XCTAssertEqual(cctv?[0].end, midnight.addingTimeInterval(1800))
        XCTAssertEqual(cctv?[1].title, "焦点访谈")
        XCTAssertEqual(cctv?[1].start, midnight.addingTimeInterval(1800))
        XCTAssertEqual(cctv?[1].end, midnight.addingTimeInterval(3600))
        let hunan = guide.schedule(for: channel("湖南卫视"))
        XCTAssertEqual(hunan?.count, 1)
        XCTAssertEqual(hunan?[0].title, "快乐大本营")
        XCTAssertEqual(hunan?[0].start, midnight)
        XCTAssertEqual(hunan?[0].end, midnight.addingTimeInterval(3600))
    }

    func testPlainXMLParsesProgrammes() throws {
        let guide = try ProgramGuide.xmltv(Data(xml.utf8), wanted: nil, from: window.from, to: window.to)
        checkProgrammes(guide)
    }

    func testGzippedGuideParses() throws {
        let data = try XCTUnwrap(Data(base64Encoded: gzippedBase64))
        XCTAssertTrue(data.starts(with: [0x1F, 0x8B]))
        let guide = try ProgramGuide.xmltv(data, wanted: nil, from: window.from, to: window.to)
        checkProgrammes(guide)
    }

    func testGzipWithFileNameParses() throws {
        let data = try XCTUnwrap(Data(base64Encoded: gzippedNamedBase64))
        let guide = try ProgramGuide.xmltv(data, wanted: nil, from: window.from, to: window.to)
        checkProgrammes(guide)
    }

    func testZippedGuideParses() throws {
        let data = try XCTUnwrap(Data(base64Encoded: zippedBase64))
        XCTAssertTrue(SubtitleArchive.isArchive(data))
        let guide = try ProgramGuide.xmltv(data, wanted: nil, from: window.from, to: window.to)
        checkProgrammes(guide)
    }

    func testZipWithoutXMLThrows() throws {
        let data = try XCTUnwrap(Data(base64Encoded: zippedNoXMLBase64))
        XCTAssertThrowsError(try ProgramGuide.xmltv(data, wanted: nil, from: window.from, to: window.to)) { error in
            XCTAssertEqual((error as? TVError)?.errorDescription,
                           "This ZIP programme guide holds no XML file.")
        }
    }

    func testCorruptGzipThrows() throws {
        let data = try XCTUnwrap(Data(base64Encoded: gzippedBase64))
        // Cut short inside the deflate payload: no trailer, wrong size.
        XCTAssertThrowsError(try ProgramGuide.xmltv(data.prefix(24), wanted: nil, from: window.from, to: window.to)) { error in
            XCTAssertEqual((error as? TVError)?.errorDescription,
                           "This programme guide file is damaged.")
        }
    }

    func testXmltvDateOffsets() {
        // 2026-11-14 00:00 +0800 == 2026-11-13 16:00 UTC.
        XCTAssertEqual(ProgramGuide.xmltvDate("20261114000000 +0800"), midnight)
        // No offset means UTC, per the XMLTV spec.
        XCTAssertEqual(ProgramGuide.xmltvDate("20261113160000"), midnight)
        // A western offset lands on the same instant.
        XCTAssertEqual(ProgramGuide.xmltvDate("20261113110000 -0500"), midnight)
        // Seconds are optional; garbage is nil, not a crash.
        XCTAssertEqual(ProgramGuide.xmltvDate("202611140000 +0800"), midnight)
        XCTAssertNil(ProgramGuide.xmltvDate("not a date"))
        XCTAssertNil(ProgramGuide.xmltvDate(nil))
    }

    func testWantedFiltersChannels() throws {
        let guide = try ProgramGuide.xmltv(Data(xml.utf8), wanted: ["cctv1"], from: window.from, to: window.to)
        XCTAssertNotNil(guide.schedule(for: channel("CCTV-1 综合")))
        XCTAssertNil(guide.schedule(for: channel("湖南卫视")))
    }

    func testDiypUsesChinaTime() {
        let json = """
            {"epg_data": [{"start": "19:00", "end": "19:30", "title": "晚间新闻"}]}
            """
        let programmes = ProgramGuide.diyp(Data(json.utf8), on: midnight)
        XCTAssertEqual(programmes.count, 1)
        XCTAssertEqual(programmes[0].title, "晚间新闻")
        // 19:00 on 2026-11-14 in Asia/Shanghai == 11:00 UTC.
        XCTAssertEqual(programmes[0].start, midnight.addingTimeInterval(19 * 3600))
        XCTAssertEqual(programmes[0].end, midnight.addingTimeInterval(19 * 3600 + 1800))
    }

    func testSearchFindsProgrammeByTitle() throws {
        let searchXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <tv>
            <channel id="cctv1"><display-name>CCTV-1</display-name></channel>
            <programme start="20261113230000 +0800" stop="20261113233000 +0800" channel="cctv1"><title>Late Show</title></programme>
            <programme start="20261114000000 +0800" stop="20261114010000 +0800" channel="cctv1"><title>Morning News</title></programme>
            <programme start="20261114010000 +0800" stop="20261114020000 +0800" channel="cctv1"><title>Evening News</title></programme>
            </tv>
            """
        let guide = try ProgramGuide.xmltv(Data(searchXML.utf8), wanted: nil, from: window.from, to: window.to)
        let channels = [channel("CCTV-1")]
        // 00:30 on 2026-11-14 in China time: Morning News is on, Evening News is next.
        let now = midnight.addingTimeInterval(1800)
        let hits = guide.search("news", in: channels, now: now)
        XCTAssertEqual(hits.map(\.programme.title), ["Morning News", "Evening News"])
        XCTAssertEqual(hits.map(\.channel.name), ["CCTV-1", "CCTV-1"])
        // Case does not matter.
        XCTAssertEqual(guide.search("NEWS", in: channels, now: now).count, 2)
        // The show that already ended is not a hit: tapping it would play live TV, not the show.
        XCTAssertTrue(guide.search("late", in: channels, now: now).isEmpty)
        // Nothing matches, and an empty query matches nothing.
        XCTAssertTrue(guide.search("sports", in: channels, now: now).isEmpty)
        XCTAssertTrue(guide.search("", in: channels, now: now).isEmpty)
        XCTAssertTrue(guide.search("   ", in: channels, now: now).isEmpty)
    }

    func testDayStringIsChinaDate() {
        XCTAssertEqual(ProgramGuide.dayString(midnight), "2026-11-14")
        // 16:30 UTC is already 00:30 the next day in Shanghai.
        XCTAssertEqual(ProgramGuide.dayString(midnight.addingTimeInterval(1800)), "2026-11-14")
        // 15:00 UTC is still 23:00 on the 13th in Shanghai — the boundary, not the next day.
        XCTAssertEqual(ProgramGuide.dayString(midnight.addingTimeInterval(-3600)), "2026-11-13")
    }
}

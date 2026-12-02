import Foundation

/// The last good channel list of one live playlist, kept on disk so opening
/// the list again shows it at once instead of a spinner (audit L2). The list
/// is still refreshed from the network in the background every time it opens:
/// the cache only decides what shows while that fetch runs, and what stays
/// when the fetch fails. One file per playlist address (SHA-256 of the URL),
/// so the cache is bounded by the number of live sources. Channel lists are
/// small and change rarely; there is no TTL — a stale list on screen beats
/// an empty list, and the background refresh keeps it current.
public actor LivePlaylistCache {
    public static let shared = LivePlaylistCache()

    /// One saved list.
    public struct Entry: Codable, Sendable {
        public let fetchedAt: Date
        public let channels: [Channel]
        public let guide: String?
    }

    private let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory ?? URL.cachesDirectory.appending(path: "LivePlaylists")
    }

    private func file(for source: LiveSource) -> URL {
        directory.appending(path: PluginChecksum.sha256(Data(source.url.absoluteString.utf8)) + ".json")
    }

    /// The saved list for `source`, or nil when it was never saved or the file is damaged.
    public func cached(for source: LiveSource) -> Entry? {
        guard let data = try? Data(contentsOf: file(for: source)) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    /// Saves `channels` (with the guide address the playlist named) for `source`, replacing any older list.
    public func save(_ channels: [Channel], guide: String?, for source: LiveSource) {
        let entry = Entry(fetchedAt: Date(), channels: channels, guide: guide)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(for: source), options: .atomic)
    }
}

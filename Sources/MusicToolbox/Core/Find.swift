import Foundation

extension Api {
    /// Music to look for: on Soulseek, on YouTube Music, or a whole YouTube playlist (the panel's Find).
    struct FindList: Decodable, Sendable {
        var slskd: Slskd?
        var items: [FindItem]
        struct Slskd: Decodable, Sendable { var ok: Bool?; var state: String? }

        enum CodingKeys: String, CodingKey { case slskd, items }
        /// One item the app can't read is left out, not the whole list.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            slskd = try? c.decodeIfPresent(Slskd.self, forKey: .slskd)
            struct Maybe: Decodable { var item: FindItem?; init(from d: Decoder) throws { item = try? FindItem(from: d) } }
            items = try c.decode([Maybe].self, forKey: .items).compactMap(\.item)
        }
    }

    struct FindItem: Decodable, Identifiable, Sendable, Equatable {
        var id: String
        var kind: String?
        var provider: String?
        var artist: String?
        var album: String?
        var track: String?
        var note: String?
        var status: String?
        var error: String?
        var searchText: String?
        var expected: [Double]?
        var candidates: [FindCandidate]?
        var chosen: Chosen?
        var playlist: Playlist?
        var got: [String: String]?
        var albumImport: AlbumImport?
        var albumDone: Bool?
        var progress: Progress?
        var have: [Have]?
        var inInbox: Bool?

        struct Chosen: Decodable, Sendable, Equatable { var name: String?; var user: String? }
        struct Playlist: Decodable, Sendable, Equatable { var id: String?; var url: String?; var title: String?; var trackCount: Double?; var loaded: Double? }
        struct AlbumImport: Decodable, Sendable, Equatable { var name: String? }
        struct Progress: Decodable, Sendable, Equatable {
            var state: String?; var files: Double?; var done: Double?; var failed: Double?; var bytes: Double?; var transferred: Double?; var reason: String?
        }
        struct Have: Decodable, Sendable, Equatable, Hashable { var albumId: Flex?; var album: String?; var track: String? }

        var isPlaylist: Bool { kind == "playlist" }
        var isYouTube: Bool { provider == "youtube" }
        var busy: Bool { ["searching", "downloading", "importing"].contains(status ?? "") }
        var picks: [FindCandidate] { candidates ?? [] }

        var title: String {
            switch kind {
            case "track": track ?? ""
            case "album": album ?? ""
            case "playlist": playlist?.title ?? "Playlist"
            default: artist ?? ""
            }
        }

        var sub: String {
            var parts: [String] = []
            switch kind {
            case "track": parts += [artist, album].compactMap { $0?.isEmpty == false ? $0 : nil } + ["song"]
            case "album": parts += [artist ?? "", "album"]
            case "playlist": parts.append("\(Int(playlist?.loaded ?? 0)) of \(playlist?.trackCount.map { String(Int($0)) } ?? "?") songs")
            default: parts.append("artist")
            }
            parts.append(isPlaylist ? "YouTube playlist" : isYouTube ? "YouTube Music" : "Soulseek")
            if let n = note, !n.isEmpty { parts.append(n) }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }

        /// The panel's wording for the status.
        var label: String {
            switch status {
            case "have": "In the library"
            case "new": "Not searched"
            case "searching": "Searching"
            case "pick": picks.isEmpty ? "Nothing found" : isPlaylist ? "Select songs" : "Pick one"
            case "notfound": "Nothing found"
            case "error": "Error"
            case "downloading": "Downloading"
            case "importing": "Importing"
            case "downloaded": "Downloaded"
            case "failed": "Failed"
            default: status ?? ""
            }
        }

        /// Songs of a playlist an earlier batch already took ("got") or is taking ("queued").
        func gotState(_ c: FindCandidate) -> String? { c.videoId.flatMap { got?[$0] } }
        var canImportAlbum: Bool { isPlaylist && !busy && albumDone != true && (got ?? [:]).values.contains("got") }
    }

    struct FindCandidate: Decodable, Identifiable, Sendable, Equatable, Hashable {
        var cid: Flex
        var user: String?
        var folder: String?
        var name: String?
        var tracks: Double?
        var bytes: Double?
        var format: String?
        var bitDepth: Double?
        var sampleRate: Double?
        var freeSlot: Bool?
        var queue: Double?
        var expected: [Double]?
        var song: Song?
        var videoId: String?
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?

        struct Song: Decodable, Sendable, Equatable, Hashable { var filename: String?; var name: String? }

        var id: String { cid.text }

        enum CodingKeys: String, CodingKey {
            case cid = "id", user, folder, name, tracks, bytes, format, bitDepth, sampleRate, freeSlot, queue, expected, song, videoId, title, artist, album, duration
        }
    }
}

extension Panel {
    func find() async throws -> Api.FindList { try await call("GET", "/api/find") }

    func findAdd(_ body: [String: Any]) async throws -> [Api.FindItem] {
        struct Added: Decodable { var items: [Api.FindItem] }
        let r: Added = try await call("POST", "/api/find", json: body)
        return r.items
    }

    func findSearch(_ id: String) async throws -> Api.FindItem { try await call("POST", "/api/find/\(id)/search") }

    func findGet(_ id: String, candidate: String, whole: Bool = false, owned: Bool? = nil) async throws -> Api.FindItem {
        var body: [String: Any] = ["candidate": candidate]
        if whole { body["whole_album"] = true }
        if let owned { body["owned"] = owned }
        return try await call("POST", "/api/find/\(id)/get", json: body)
    }

    func findGetPlaylist(_ id: String, candidates: [String], owned: Bool) async throws -> Api.FindItem {
        try await call("POST", "/api/find/\(id)/get-playlist", json: ["candidates": candidates, "owned": owned])
    }

    func findImportAlbum(_ id: String, album: String) async throws -> Api.FindItem {
        try await call("POST", "/api/find/\(id)/import-album", json: ["album": album])
    }

    func findRemove(_ id: String) async throws {
        let _: Api.Ignored = try await call("DELETE", "/api/find/\(id)")
    }
}

/// The Find list, kept fresh while something on it is searching or downloading.
@Observable @MainActor
final class FindStore {
    static let shared = FindStore()

    var items: [Api.FindItem] = []
    var slskd: Api.FindList.Slskd?
    var error: String?
    var loaded = false
    var working: Set<String> = []

    var busy: Bool { items.contains(where: \.busy) }
    var searching: Bool { items.contains { $0.status == "searching" } }

    func load() async {
        guard let panel = Config.panel else { return }
        do {
            let l = try await panel.find()
            if l.items != items { items = l.items }
            slskd = l.slskd
            error = nil
        } catch is CancellationError {
        } catch { self.error = DeviceSession.describe(error) }
        loaded = true
    }

    /// While the page is open: every 2 s while something searches, 5 s while something downloads, else 30 s.
    func watch() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: .seconds(searching ? 2 : busy ? 5 : 30))
        }
    }

    @discardableResult
    func add(_ body: [String: Any]) async -> Api.FindItem? {
        guard let panel = Config.panel else { return nil }
        do {
            let added = try await panel.findAdd(body)
            await load()
            error = nil
            return added.first
        } catch { self.error = DeviceSession.describe(error); return nil }
    }

    func run(_ id: String, _ action: @escaping (Panel) async throws -> Api.FindItem) async {
        guard let panel = Config.panel else { return }
        working.insert(id)
        defer { working.remove(id) }
        do {
            let it = try await action(panel)
            if let i = items.firstIndex(where: { $0.id == id }) { items[i] = it }
            error = nil
        } catch { self.error = DeviceSession.describe(error) }
    }

    func remove(_ id: String) async {
        guard let panel = Config.panel else { return }
        do { try await panel.findRemove(id); items.removeAll { $0.id == id } } catch { self.error = DeviceSession.describe(error) }
    }
}

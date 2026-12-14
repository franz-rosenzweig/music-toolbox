import Foundation

extension Api {
    /// The server's own CD drive: put a CD in and it rips, checks against AccurateRip and imports by
    /// itself. GET /api/cd is its status; there is nothing to start or stop. Numbers come as Double
    /// because the panel may write 4 or 4.0.
    struct CD: Decodable, Sendable, Equatable {
        var state: String?
        var active: Bool?
        var show: Bool?
        var album: String?
        var artist: String?
        var folder: String?
        var disc: Double?
        var discs: Double?
        var tracks: Double?
        var titles: [String?]?
        var cover: Bool?
        var coverUrl: String?
        var overall: Double?
        var track: Double?
        var title: String?
        var trackPct: Double?
        var label: String?
        var result: String?
        var accurate: [Double]?
        var message: String?
        var started: Double?
        var finished: Double?

        var isActive: Bool { active ?? false }
        var shown: Bool { show ?? false }
        /// Ended well: in the library, in Needs you, or held for the rest of its set.
        var ok: Bool { ["library", "needs you", "waiting"].contains(result ?? "") }
        var failed: Bool { !isActive && !ok && result != nil && result != "skipped" }
        var name: String { album ?? folder ?? "CD" }
        var percent: Int { Int((overall ?? 0).rounded()) }
        var trackCount: Int { Int(tracks ?? 0) }
        var current: Int { Int(track ?? 0) }

        var sub: String {
            var parts: [String] = []
            if let a = artist, !a.isEmpty { parts.append(a) }
            if let n = discs, n > 1 { parts.append("Disc \(Int(disc ?? 1)) of \(Int(n))") }
            return parts.joined(separator: " · ")
        }

        /// How full each track's segment is, 0...1, as the panel draws it.
        func fill(_ i: Int) -> Double {
            if !isActive || state == "importing" || i < current { return 1 }
            return i == current ? min(1, max(0, (trackPct ?? 0) / 100)) : 0
        }

        func titled(_ i: Int) -> String? {
            guard let t = titles, i >= 1, i <= t.count, let s = t[i - 1] else { return nil }
            return s
        }
    }
}

extension Panel {
    func cd() async throws -> Api.CD { try await call("GET", "/api/cd") }
}

/// Watches the server's CD drive: every 2 s while a CD is in work, every 12 s otherwise so the next
/// one shows up by itself. When a rip ends, Needs You is read again (the album may be waiting there).
@Observable @MainActor
final class CDStore {
    static let shared = CDStore()
    var cd: Api.CD?

    var showing: Api.CD? { cd?.shown == true ? cd : nil }
    var ripping: Api.CD? { cd?.isActive == true ? cd : nil }

    func watch() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(for: .seconds(cd?.isActive == true ? 2 : 12))
        }
    }

    func load() async {
        guard let panel = Config.panel else { cd = nil; return }
        do {
            let now = try await panel.cd()
            let ended = cd?.isActive == true && !now.isActive
            if now != cd { cd = now }
            if ended { await NeedsStore.shared.load() }
        } catch is CancellationError {
        } catch PanelError.network {
            // a blip: keep what was shown, the next ask fixes it
        } catch {
            cd = nil // a panel without the CD ripper
        }
    }
}

extension Fmt {
    /// "now", "5m", "3h", "2d": how long ago, the way the panel writes it.
    static func ago(_ unix: Double, now: Date = Date()) -> String {
        let d = max(0, now.timeIntervalSince1970 - unix)
        if d < 90 { return "now" }
        if d < 3600 { return "\(Int(d / 60))m" }
        if d < 86400 * 2 { return "\(Int(d / 3600))h" }
        return "\(Int(d / 86400))d"
    }
}

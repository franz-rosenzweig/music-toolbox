import SwiftUI

/// Find: music to look for on Soulseek or YouTube Music, or a whole YouTube playlist, with the pick
/// beside it. Downloads land in the import inbox, where auto-import or Needs You takes over.
struct FindView: View {
    @State private var store = FindStore.shared
    @State private var selection: String?
    @State private var adding = false

    private var selected: Api.FindItem? { store.items.first { $0.id == selection } ?? store.items.first }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.items) { FindRow(item: $0).tag($0.id) }
                }
                .environment(\.defaultMinListRowHeight, 48)
                .remade(whenEmpty: store.items.isEmpty)
                if let s = store.slskd {
                    Divider()
                    HStack(spacing: 6) {
                        Circle().fill(s.ok == true ? .green : .red).frame(width: 7, height: 7)
                        Text(s.ok == true ? "Soulseek" : "Soulseek · \(s.state ?? "off")").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .frame(width: 330)
            Divider()
            Group {
                if let it = selected { FindDetail(item: it).id(it.id) }
                else if store.loaded { Image(systemName: "binoculars").font(.system(size: 44, weight: .light)).foregroundStyle(.tertiary) }
                else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Find")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Find", systemImage: "plus") { adding = true }
                Button("Reload", systemImage: "arrow.clockwise") { Task { await store.load() } }
            }
        }
        .sheet(isPresented: $adding) {
            FindAddSheet { id in
                adding = false
                if let id { selection = id }
            }
        }
        .overlay(alignment: .top) {
            if let e = store.error { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).padding(8).background(.regularMaterial, in: Capsule()).padding(.top, 8) }
        }
        .task { await store.watch() }
    }
}

struct FindRow: View {
    let item: Api.FindItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.isPlaylist ? "music.note.list" : item.isYouTube ? "play.rectangle" : "arrow.down.circle")
                .frame(width: 32, height: 32).background(.quaternary, in: RoundedRectangle(cornerRadius: 6)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Text(item.sub).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            FindStatus(item: item).fixedSize()
        }
        .frame(height: 40)
    }
}

struct FindStatus: View {
    let item: Api.FindItem

    var body: some View {
        HStack(spacing: 4) {
            if item.busy { ProgressView().controlSize(.mini) }
            Text(item.label).font(.caption.weight(.medium)).foregroundStyle(color)
        }
    }

    private var color: Color {
        switch item.status {
        case "have", "downloaded": .green
        case "pick": item.picks.isEmpty ? .secondary : .orange
        case "error", "failed": .red
        default: .secondary
        }
    }
}

// MARK: adding

struct FindAddSheet: View {
    var done: (String?) -> Void
    @State private var store = FindStore.shared
    @State private var source = "soulseek"
    @State private var artist = ""
    @State private var album = ""
    @State private var track = ""
    @State private var playlist = ""
    @State private var note = ""
    @State private var auto = true
    @State private var sending = false

    private var ready: Bool {
        switch source {
        case "youtube-playlist": !playlist.trimmingCharacters(in: .whitespaces).isEmpty
        case "youtube": !(artist + album + track).trimmingCharacters(in: .whitespaces).isEmpty
        default: !artist.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        Form {
            Picker("Source", selection: $source) {
                Text("Soulseek").tag("soulseek")
                Text("YouTube Music").tag("youtube")
                Text("YouTube Playlist").tag("youtube-playlist")
            }
            if source == "youtube-playlist" {
                TextField("Playlist URL", text: $playlist)
            } else {
                TextField("Artist", text: $artist)
                TextField("Album", text: $album)
                TextField("Song", text: $track)
            }
            TextField("Note", text: $note)
            if source == "soulseek" { Toggle("Download when sure", isOn: $auto) }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Find") { Task { await send() } }.disabled(!ready || sending)
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        var body: [String: Any] = ["provider": source]
        func put(_ k: String, _ v: String) { let t = v.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { body[k] = t } }
        if source == "youtube-playlist" { put("playlist", playlist) } else { put("artist", artist); put("album", album); put("track", track) }
        put("note", note)
        if source == "soulseek" { body["auto"] = auto }
        if let it = await store.add(body) { done(it.id) }
    }
}

// MARK: one item

struct FindDetail: View {
    let item: Api.FindItem
    @State private var store = FindStore.shared
    @State private var owned = false
    @State private var chosen: Set<String> = []
    @State private var albumName = ""
    @State private var confirmRemove = false

    private var working: Bool { store.working.contains(item.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if item.status == "searching" {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(item.searchText ?? "").monospaced().foregroundStyle(.secondary) }
                }
                if let e = item.error, !e.isEmpty { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if let have = item.have, !have.isEmpty, item.status == "have" || item.status == "downloaded" { haveList(have) }
                if !item.isYouTube && item.status == "downloading", let p = item.progress { soulseekProgress(p) }
                if !item.isYouTube && item.status == "downloaded" { arrived }
                if item.canImportAlbum { importAlbum }
                if showPicks {
                    if item.isPlaylist { playlistPick }
                    else if item.isYouTube { youtubePick }
                    else { soulseekPick }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            albumName = item.albumImport?.name ?? item.playlist?.title ?? ""
            chosen = Set(item.picks.filter { item.gotState($0) == nil }.map(\.id))
        }
        .onChange(of: item.got) { _, got in
            // songs an earlier batch took come off the selection, the way the panel draws them
            chosen.subtract(item.picks.filter { c in c.videoId.map { got?[$0] != nil } ?? false }.map(\.id))
        }
        .confirmationDialog("Remove \(item.title)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { Task { await store.remove(item.id) } }
        }
    }

    private var showPicks: Bool {
        !item.picks.isEmpty && (["pick", "failed"].contains(item.status ?? "") || (item.isPlaylist && item.status == "downloaded"))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.title2.weight(.semibold)).lineLimit(2)
                Text(item.sub).foregroundStyle(.secondary).lineLimit(2)
                FindStatus(item: item)
            }
            .layoutPriority(1)
            Spacer()
            if ["have", "new", "notfound", "error", "pick", "failed", "downloaded"].contains(item.status ?? "") {
                Button(["new", "have"].contains(item.status ?? "") ? "Search" : "Search Again", systemImage: "magnifyingglass") {
                    Task { await store.run(item.id) { try await $0.findSearch(item.id) } }
                }
                .fixedSize()
                .disabled(working)
            }
            Button("Remove", systemImage: "xmark") { confirmRemove = true }.labelStyle(.iconOnly).fixedSize()
        }
    }

    private func haveList(_ have: [Api.FindItem.Have]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(have.prefix(4).enumerated()), id: \.offset) { _, h in
                Text([h.album, h.track].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.green.opacity(0.15), in: Capsule())
            }
        }
    }

    private func soulseekProgress(_ p: Api.FindItem.Progress) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: min(1, (p.transferred ?? 0) / max(1, p.bytes ?? 1)))
            Text("\(Int(p.done ?? 0)) / \(Int(p.files ?? 0)) · \(Fmt.size(Int64(p.transferred ?? 0))) / \(Fmt.size(Int64(p.bytes ?? 0))) · \(p.state ?? "")\(item.chosen?.user.map { " · \($0)" } ?? "")")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var arrived: some View {
        HStack(spacing: 6) {
            if item.inInbox == true {
                Text("In the import inbox")
                Button("Needs You") { Nav.shared.place = .needs }.buttonStyle(.link)
            } else if item.have?.isEmpty != false { Text("Imported") }
            if let n = item.chosen?.name { Text("· \(n)").foregroundStyle(.secondary) }
        }
        .font(.callout)
    }

    private var importAlbum: some View {
        HStack {
            TextField("Album", text: $albumName).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            Button("Import as One Album") {
                let name = albumName.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { await store.run(item.id) { try await $0.findImportAlbum(item.id, album: name) } }
            }
            .disabled(working || albumName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // Soulseek: the best folders
    private var soulseekPick: some View {
        Rows(items: Array(item.picks.prefix(6))) { c in
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name ?? "").lineLimit(1).help(c.folder ?? "")
                    if let s = c.song?.name { Text(s).font(.callout).lineLimit(1) }
                    Text(folderLine(c)).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if item.kind == "track" && c.song != nil {
                    Button("Song") { get(c) }
                    Button("Album") { get(c, whole: true) }
                } else {
                    Button("Get") { get(c) }
                }
            }
            .disabled(working)
        }
    }

    /// "flac 16/44.1 · 10 / 10 tracks · 312 MB · harbourfan"
    private func folderLine(_ c: Api.FindCandidate) -> String {
        var parts: [String] = []
        var f = c.format ?? ""
        if let b = c.bitDepth { f += " \(Int(b))/\(String(format: "%g", ((c.sampleRate ?? 0) / 100).rounded() / 10))" }
        if !f.isEmpty { parts.append(f) }
        var t = "\(Int(c.tracks ?? 0))"
        if let e = c.expected, !e.isEmpty { t += " / " + e.map { String(Int($0)) }.joined(separator: " or ") }
        parts.append(t + (Int(c.expected?.last ?? c.tracks ?? 0) == 1 ? " track" : " tracks"))
        parts.append(Fmt.size(Int64(c.bytes ?? 0)))
        if let u = c.user { parts.append(u + (c.freeSlot == false ? " · queue \(Int(c.queue ?? 0))" : "")) }
        return parts.joined(separator: " · ")
    }

    private func get(_ c: Api.FindCandidate, whole: Bool = false) {
        Task { await store.run(item.id) { try await $0.findGet(item.id, candidate: c.id, whole: whole) } }
    }

    private func songLine(_ c: Api.FindCandidate) -> String {
        [c.artist, c.album].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    // YouTube Music: one song
    private var youtubePick: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("I own this recording", isOn: $owned)
            Rows(items: Array(item.picks.prefix(6))) { c in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title ?? c.name ?? "").fontWeight(.medium).lineLimit(1)
                        Text(songLine(c)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(c.duration.map { Fmt.clock(Int($0)) } ?? "").monospacedDigit().foregroundStyle(.secondary)
                    Button("Download") { Task { await store.run(item.id) { try await $0.findGet(item.id, candidate: c.id, owned: true) } } }
                        .disabled(!owned || working)
                }
            }
        }
    }

    // A YouTube playlist: every song, ticked unless an earlier batch took it
    private var playlistPick: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Select All") { chosen = Set(item.picks.map(\.id)) }
                if !(item.got ?? [:]).isEmpty { Button("Select New") { chosen = Set(item.picks.filter { item.gotState($0) == nil }.map(\.id)) } }
                Button("Select None") { chosen = [] }
                Spacer()
                Text("\(chosen.count) selected").monospacedDigit().foregroundStyle(.secondary)
            }
            .controlSize(.small)
            Rows(items: item.picks) { c in
                HStack(spacing: 10) {
                    Toggle("", isOn: Binding(get: { chosen.contains(c.id) }, set: { on in if on { chosen.insert(c.id) } else { chosen.remove(c.id) } }))
                        .labelsHidden().toggleStyle(.checkbox)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title ?? c.name ?? "").fontWeight(.medium).lineLimit(1)
                        Text(songLine(c)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let g = item.gotState(c) {
                        Text(g == "got" ? "Downloaded" : "Queued").font(.caption.weight(.medium))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background((g == "got" ? Color.green : Color.gray).opacity(0.18), in: Capsule())
                    }
                    Text(c.duration.map { Fmt.clock(Int($0)) } ?? "").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack {
                Toggle("I own the selected recordings", isOn: $owned)
                Spacer()
                Button("Download Selected") {
                    let ids = item.picks.map(\.id).filter { chosen.contains($0) }
                    Task { await store.run(item.id) { try await $0.findGetPlaylist(item.id, candidates: ids, owned: true) } }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!owned || chosen.isEmpty || working)
            }
        }
    }
}

/// Rows in a rounded box with lines between, the way the queue is drawn.
private struct Rows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                if i > 0 { Divider().padding(.leading, 14) }
                row(it).padding(.horizontal, 14).padding(.vertical, 9)
            }
        }
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }
}

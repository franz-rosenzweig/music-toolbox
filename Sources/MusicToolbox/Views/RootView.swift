import SwiftUI

struct RootView: View {
    @State private var nav = Nav.shared
    @State private var store = DeviceStore.shared
    @State private var uploads = UploadStore.shared
    @State private var needs = NeedsStore.shared
    @State private var cds = CDStore.shared
    @State private var finds = FindStore.shared
    @AppStorage("panelURL") private var panelURL = ""
    @AppStorage("panelUser") private var panelUser = ""

    /// Reads the stored address and user (so the view follows Connect), or the environment's.
    private var configured: Bool {
        _ = (panelURL, panelUser)
        return Config.panelURL != nil && !Config.user.isEmpty
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $nav.place) {
                Label("Needs You", systemImage: "tray")
                    .badge(needs.open)
                    .tag(Place.needs)
                Label("Find", systemImage: "binoculars")
                    .badge(finds.items.filter { $0.status == "pick" && !$0.picks.isEmpty }.count)
                    .tag(Place.find)
                Label("Upload", systemImage: "arrow.up.circle")
                    .badge(uploads.jobs.filter { $0.state != .done }.count)
                    .tag(Place.upload)
                Label("Library", systemImage: "magnifyingglass").tag(Place.library)
                Label("Rip", systemImage: "opticaldisc").tag(Place.rip)
                Label("History", systemImage: "clock.arrow.circlepath").tag(Place.history)
                Label("Activity", systemImage: "list.bullet.rectangle").tag(Place.activity)
                Section("Devices") {
                    ForEach(store.devices) { v in
                        Label(v.title, systemImage: "sdcard")
                            .badge(nav.sessions[v.id]?.items.count ?? 0)
                            .tag(Place.device(v.id))
                    }
                    ForEach(store.candidates) { v in
                        Label(v.name, systemImage: "externaldrive")
                            .foregroundStyle(.secondary)
                            .tag(Place.setup(v.id))
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let cd = cds.ripping { CDMini(cd: cd) }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            Group {
                if !configured {
                    SettingsForm(firstRun: true)
                        .frame(maxWidth: 480)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch nav.place {
                    case .needs, nil: NeedsView()
                    case .find: FindView()
                    case .upload: UploadView()
                    case .library: LibraryView()
                    case .rip: RipView()
                    case .history: HistoryView()
                    case .activity: ActivityView()
                    case .device(let id):
                        if let v = store.volumes.first(where: { $0.id == id }) { DeviceView(session: nav.session(for: v)) } else { Color.clear }
                    case .setup(let id):
                        if let v = store.volumes.first(where: { $0.id == id }) { SetupView(volume: v) } else { Color.clear }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { SignInBar() }
        }
        .safeAreaInset(edge: .bottom) { PlayerBar() }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, Player.shared.track == nil ? 0 : 70) }
        .task { await cds.watch() }
        .task {
            while !Task.isCancelled {
                await needs.load()
                await finds.load()
                try? await Task.sleep(for: .seconds(45))
            }
        }
        .onChange(of: store.volumes) { _, vols in
            if case .device(let id) = nav.place, !vols.contains(where: { $0.id == id }) { nav.place = .needs }
            if case .setup(let id) = nav.place, !vols.contains(where: { $0.id == id }) { nav.place = .needs }
        }
    }
}

extension View {
    /// For a List that can be on screen before its rows are: macOS then leaves every row at its default 24 points, whatever
    /// is in it (covers and second lines cut off). So the list is made anew once, when its first rows arrive.
    func remade(whenEmpty empty: Bool) -> some View { modifier(RemadeOnce(empty: empty)) }
}

private struct RemadeOnce: ViewModifier {
    let empty: Bool
    @State private var filled = false

    func body(content: Content) -> some View {
        content
            .id(filled)
            .onChange(of: empty, initial: true) { if !empty { filled = true } }
    }
}

/// Tailscale is holding the connection to the server until someone signs in.
struct SignInBar: View {
    @State private var signIn = SignIn.shared

    var body: some View {
        if let url = signIn.url {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill").foregroundStyle(.orange)
                Text("Tailscale Sign-In").font(.headline)
                Spacer()
                Button("Open") { NSWorkspace.shared.open(url) }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

/// An unmarked disk: which kind of device is it?
struct SetupView: View {
    let volume: Volume
    @State private var store = DeviceStore.shared
    @State private var nav = Nav.shared
    @State private var failed = false

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive").font(.system(size: 44)).foregroundStyle(.secondary)
            Text(volume.name).font(.title2.weight(.semibold))
            Text("\(Fmt.size(volume.free)) free of \(Fmt.size(volume.total))").foregroundStyle(.secondary)
            VStack(spacing: 8) {
                ForEach(DeviceProfile.builtIn) { p in
                    Button(p.name) {
                        Task {
                            do { try await store.setUp(volume, profile: p); nav.place = .device(volume.id) } catch { failed = true }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(width: 220)
                }
            }
            if failed { Label("Can’t write to the disk", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(volume.name)
    }
}

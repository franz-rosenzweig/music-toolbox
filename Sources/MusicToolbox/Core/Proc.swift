import Foundation

/// Runs a program and waits for it; cancelling the task stops the program.
enum Proc {
    struct Output: Sendable {
        var status: Int32
        var stdout: Data
        var stderr: Data
        var text: String { String(decoding: stdout, as: UTF8.self) }
        var errText: String { String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func add(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
        var value: Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    static func run(_ exe: String, _ args: [String], input: Data? = nil, env: [String: String] = [:],
                    onStdout: (@Sendable (Data) -> Void)? = nil) async throws -> Output {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if !env.isEmpty { p.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new } }
        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = input == nil ? FileHandle.nullDevice : inp
        let outSink = Sink(), errSink = Sink()
        let link = SignIn.Watch()
        let group = DispatchGroup()
        func pump(_ fh: FileHandle, _ sink: Sink, _ also: (@Sendable (Data) -> Void)?) {
            group.enter()
            DispatchQueue.global().async {
                while true {
                    let d = fh.availableData
                    if d.isEmpty { break }
                    sink.add(d)
                    also?(d)
                }
                group.leave()
            }
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Output, Error>) in
                p.terminationHandler = { proc in
                    // the pipes close with the program; a stray child that keeps one open must not hold us
                    _ = group.wait(timeout: .now() + 2)
                    link.done()
                    cont.resume(returning: Output(status: proc.terminationStatus, stdout: outSink.value, stderr: errSink.value))
                }
                do { try p.run() } catch { cont.resume(throwing: error); return }
                pump(out.fileHandleForReading, outSink) { d in link.done(); onStdout?(d) }
                pump(err.fileHandleForReading, errSink) { _ in link.look(errSink.value) }
                if let input {
                    inp.fileHandleForWriting.write(input)
                    try? inp.fileHandleForWriting.close()
                }
            }
        } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }
}

/// Tailscale SSH in check mode holds a new connection until someone signs in at a link it prints on
/// stderr, and ssh waits without a word. The link is caught here, from ssh or from rsync's ssh, and
/// shown until every program that printed it has got through or stopped.
@Observable @MainActor
final class SignIn {
    static let shared = SignIn()
    private(set) var url: URL?
    private var waiting = 0

    fileprivate func add(_ u: URL) { waiting += 1; url = u }
    fileprivate func remove() { waiting = max(0, waiting - 1); if waiting == 0 { url = nil } }

    nonisolated static func link(in d: Data) -> URL? {
        let s = String(decoding: d, as: UTF8.self)
        guard let m = s.firstMatch(of: #/https://login\.tailscale\.com/[^\s"'<>]+/#) else { return nil }
        return URL(string: String(m.0))
    }

    /// One program's part: it is waiting from the moment the link shows until output comes or it ends.
    final class Watch: @unchecked Sendable {
        private let lock = NSLock()
        private var state = 0 // 0 nothing seen, 1 waiting at the link, 2 past it

        func look(_ err: Data) {
            guard err.count < 16_384 else { return }
            lock.lock()
            if state == 0, let u = SignIn.link(in: err) {
                state = 1
                Task { @MainActor in SignIn.shared.add(u) }
            }
            let through = state == 1 && String(decoding: err, as: UTF8.self).contains("Authentication checked")
            lock.unlock()
            if through { done() }
        }

        func done() {
            lock.lock(); defer { lock.unlock() }
            guard state == 1 else { if state == 0 { state = 2 }; return }
            state = 2
            Task { @MainActor in SignIn.shared.remove() }
        }
    }
}

/// Cuts a stream into lines at \n and \r (rsync redraws its progress with \r).
final class LineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func feed(_ d: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        buffer.append(d)
        var lines: [String] = []
        while let i = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let line = buffer[buffer.startIndex..<i]
            buffer = Data(buffer[buffer.index(after: i)...])
            if !line.isEmpty { lines.append(String(decoding: line, as: UTF8.self)) }
        }
        return lines
    }
}

/// The music on the server, reached the way the Mac scripts reach it: ssh and rsync. The queue, the
/// sync history and everything else about the library go through the panel's API; ssh is only the road
/// the files travel.
struct Remote: Sendable {
    var target: String
    var musicPath: String

    static var sshExe: String { ProcessInfo.processInfo.environment["MUSIC_SSH"] ?? "/usr/bin/ssh" }

    /// BatchMode: the app cannot answer a password prompt, so a key must do the work.
    static let sshOptions = ["-o", "BatchMode=yes", "-o", "ControlMaster=auto", "-o", "ControlPath=/tmp/mt-%C",
                             "-o", "ControlPersist=120", "-o", "ConnectTimeout=10"]

    var sshCommand: String { ([Remote.sshExe] + Remote.sshOptions).joined(separator: " ") }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    func run(_ command: String, input: Data? = nil) async throws -> Proc.Output {
        try await Proc.run(Remote.sshExe, Remote.sshOptions + [target, command], input: input)
    }

    func librarySize() async throws -> Int64 {
        let o = try await run("du -sb \(Remote.quote(musicPath)) | cut -f1")
        return Int64(o.text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    /// Can rsync read the library at all? Fails fast with the reason.
    func check(rsync: String) async throws {
        let o = try await Proc.run(rsync, ["--list-only", "-s", "-e", sshCommand, "\(target):\(musicPath)/"])
        guard o.status == 0 else { throw RemoteError(o.errText.isEmpty ? "Can’t read the library" : o.errText) }
    }
}

struct RemoteError: LocalizedError {
    var detail: String
    init(_ detail: String) { self.detail = detail }
    var errorDescription: String? { detail.split(separator: "\n").first.map(String.init) ?? detail }
}

import SwiftUI

/// The server's CD drive at the top of Needs You: the CD, a segment per track, and where it is.
struct CDCard: View {
    let cd: Api.CD

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if cd.cover == true, let path = cd.coverUrl {
                    CoverView(albumID: nil, path: path, size: 44)
                } else {
                    Image(systemName: "opticaldisc").font(.system(size: 20)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(cd.name).font(.headline).lineLimit(1)
                    if !cd.sub.isEmpty { Text(cd.sub).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if cd.isActive {
                    ProgressView().controlSize(.small)
                    Text("\(cd.percent)%").monospacedDigit().foregroundStyle(.secondary)
                } else if cd.ok {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                } else if cd.failed {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.red).help(cd.message ?? "")
                }
            }
            bar
            now
        }
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var bar: some View {
        if cd.trackCount > 0 && (cd.isActive || cd.ok) {
            HStack(spacing: 3) {
                ForEach(1...cd.trackCount, id: \.self) { i in
                    Segment(fill: cd.fill(i), color: cd.isActive ? .accentColor : .green)
                        .help(cd.titled(i).map { "\(i). \($0)" } ?? "\(i)")
                }
            }
        } else if cd.isActive {
            Segment(fill: (cd.overall ?? 0) / 100, color: .accentColor)
        }
    }

    @ViewBuilder private var now: some View {
        HStack(spacing: 10) {
            if cd.state == "ripping" {
                Text("\(cd.current)/\(cd.trackCount)").monospacedDigit()
                if let t = cd.title ?? cd.titled(cd.current) { Text(t).lineLimit(1) }
                if let l = cd.label { Text(l).foregroundStyle(.secondary) }
            } else {
                if let l = cd.label { Text(l) }
                if let a = cd.accurate, a.count == 2 { Text("AccurateRip \(Int(a[0]))/\(Int(a[1]))").foregroundStyle(.secondary) }
                if !cd.isActive, let f = cd.finished { Text(Fmt.ago(f)).monospacedDigit().foregroundStyle(.secondary) }
            }
        }
        .font(.callout)
    }

    private struct Segment: View {
        let fill: Double
        let color: Color

        var body: some View {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(color).frame(width: g.size.width * fill)
                }
            }
            .frame(height: 6)
        }
    }
}

/// The sidebar's line while the server rips a CD; it opens Needs You.
struct CDMini: View {
    let cd: Api.CD

    var body: some View {
        Button { Nav.shared.place = .needs } label: {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(cd.name).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(cd.percent)%").monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

import SwiftUI

struct StreamView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            WebViewRep(web: model.web)
                .ignoresSafeArea()

            if model.settings.virtualPad && !model.showOverlay {
                VirtualPadView()
                    .opacity(model.settings.padOpacity)
                    .transition(.opacity)
            }

            if model.settings.showStats && model.live {
                VStack {
                    HStack {
                        StatsHUD(stats: model.stats, start: model.sessionStart)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.top, 10).padding(.leading, 56)
                .allowsHitTesting(false)
            }

            // Always-available floating button for touch users.
            if !model.showOverlay {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            model.showOverlay = true
                        } label: {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 15, weight: .bold))
                                .frame(width: 38, height: 38)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .foregroundStyle(.white)
                        .opacity(0.55)
                        .padding(.top, 8).padding(.trailing, 10)
                    }
                    Spacer()
                }
            }

            if model.showOverlay {
                Color.black.opacity(0.5).ignoresSafeArea()
                    .onTapGesture { model.showOverlay = false }
                MenuView(title: model.live ? "Game menu" : "CloudDeck menu")
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.showOverlay)
    }
}

struct StatsHUD: View {
    @EnvironmentObject var model: AppModel
    let stats: StreamStats
    let start: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                cell("PING", String(format: "%.0f ms", stats.rttMs), color: ping)
                cell("FPS", String(format: "%.0f", stats.fps), color: stats.fps >= 50 ? .green : .orange)
                cell("Mbps", String(format: "%.1f", stats.mbps), color: .white)
                cell("LOSS", String(format: "%.1f%%", stats.lossPct), color: stats.lossPct < 1 ? .green : .red)
            }
            HStack(spacing: 10) {
                Text(stats.width > 0 ? "\(stats.width)x\(stats.height)" : "-")
                Text(String(format: "jitter %.0f ms", stats.jitterMs))
                Text(String(format: "decode %.1f ms", stats.decodeMs))
                if let start = start {
                    TimelineView(.periodic(from: start, by: 1)) { ctx in
                        Text(Self.elapsed(from: start, to: ctx.date))
                    }
                }
            }
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var ping: Color {
        stats.rttMs < 50 ? .green : (stats.rttMs < 100 ? .yellow : .red)
    }

    private func cell(_ label: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 8, weight: .heavy)).foregroundStyle(.white.opacity(0.55))
            Text(value).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(color)
        }
    }

    static func elapsed(from a: Date, to b: Date) -> String {
        let s = max(0, Int(b.timeIntervalSince(a)))
        return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}

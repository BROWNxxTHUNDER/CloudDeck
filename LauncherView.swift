import SwiftUI

struct LauncherView: View {
    @EnvironmentObject var model: AppModel
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        ZStack {
            background
            VStack(spacing: 14) {
                header
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 14) {
                            let items = model.launcherItems
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                                card(item, focused: i == model.launcherFocus)
                                    .id(item.id)
                                    .onTapGesture {
                                        model.launcherFocus = i
                                        model.launch(item.url)
                                    }
                                    .contextMenu {
                                        if !item.isDefault {
                                            Button(role: .destructive) { model.remove(item) } label: {
                                                Label("Remove", systemImage: "trash")
                                            }
                                        }
                                    }
                            }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                    }
                    .onChange(of: model.launcherFocus) { idx in
                        let items = model.launcherItems
                        if idx < items.count { withAnimation { proxy.scrollTo(items[idx].id, anchor: .center) } }
                    }
                }
                hints
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)

            if model.showOverlay {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture { model.showOverlay = false }
                MenuView(title: "Settings")
            }
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.03), Color(white: 0.08)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [model.accent.opacity(0.35), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "cloud.bolt.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(model.accent)
            Text("CloudDeck")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
            Spacer()
            if let name = model.controllers.controllerName {
                chip(icon: "gamecontroller.fill", text: name + batteryText)
            } else {
                chip(icon: "gamecontroller", text: "No controller")
            }
            chip(icon: batteryIcon, text: "\(Int(max(UIDevice.current.batteryLevel, 0) * 100))%")
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                chip(icon: "clock", text: ctx.date.formatted(date: .omitted, time: .shortened))
            }
        }
    }

    private var batteryText: String {
        if let b = model.controllers.batteryLevel { return " \(Int(b * 100))%" }
        return ""
    }

    private var batteryIcon: String {
        UIDevice.current.batteryState == .charging ? "battery.100.bolt" : "battery.75"
    }

    private func chip(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: Capsule())
    }

    private func card(_ item: Shortcut, focused: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: item.symbol)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(focused ? .white : model.accent)
            Spacer(minLength: 0)
            Text(item.title)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(URL(string: item.url)?.host ?? "")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(focused ? model.accent.opacity(0.55) : Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(focused ? Color.white : Color.white.opacity(0.08), lineWidth: focused ? 2.5 : 1)
        )
        .shadow(color: focused ? model.accent.opacity(0.7) : .clear, radius: 16)
        .scaleEffect(focused ? 1.05 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
    }

    private var hints: some View {
        HStack(spacing: 18) {
            hint("A", "Launch")
            hint("Y", "Remove")
            hint("☰", "Settings")
            Spacer()
            Text("In a stream: hold View + Menu for the overlay")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func hint(_ glyph: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(glyph)
                .font(.system(size: 12, weight: .heavy))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(0.18)))
            Text(label).font(.system(size: 12, weight: .semibold))
        }
    }
}

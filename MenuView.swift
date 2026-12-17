import SwiftUI

/// Controller-navigable settings / in-stream menu. Focus lives in AppModel.menuFocus.
struct MenuView: View {
    @EnvironmentObject var model: AppModel
    let title: String

    var body: some View {
        let rows = model.menuRows()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                Text("D-pad: move/adjust   A: select   B: close")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            RowView(row: row, focused: i == model.menuFocus)
                                .id(row.id)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    model.menuFocus = i
                                    model.activate(row)
                                }
                        }
                    }
                }
                .onChange(of: model.menuFocus) { idx in
                    if idx >= 0 && idx < rows.count {
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(rows[idx].id, anchor: .center) }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 440)
        .frame(maxHeight: 330)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(radius: 30)
    }
}

private struct RowView: View {
    @EnvironmentObject var model: AppModel
    let row: MenuRow
    let focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .frame(width: 24)
                .foregroundStyle(focused ? .white : model.accent)
            Text(row.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(focused ? model.accent.opacity(0.6) : Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(focused ? Color.white.opacity(0.9) : .clear, lineWidth: 2)
        )
    }

    @ViewBuilder private var trailing: some View {
        switch row.kind {
        case .action:
            EmptyView()
        case .toggle(let b):
            Text(b.wrappedValue ? "ON" : "OFF")
                .font(.system(size: 11, weight: .heavy))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(b.wrappedValue ? Color.white.opacity(0.9) : Color.white.opacity(0.15)))
                .foregroundStyle(b.wrappedValue ? Color.black : Color.white)
        case .slider(let b, let range, let step):
            HStack(spacing: 8) {
                Slider(value: b, in: range, step: step)
                    .tint(.white)
                    .frame(width: 130)
                Text(String(format: "%.2f", b.wrappedValue))
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 34, alignment: .trailing)
            }
        case .cycle(let label, _, _):
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                Text(label).font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 11))
        }
    }
}

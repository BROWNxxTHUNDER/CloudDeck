import SwiftUI

/// On-screen Xbox-style controller that feeds the injected gamepad shim.
/// Button bit positions follow the W3C "standard" gamepad mapping.
struct VirtualPadView: View {
    @EnvironmentObject var model: AppModel

    @State private var mask = 0
        @State private var lx = 0.0
    @State private var ly = 0.0
    @State private var rx = 0.0
    @State private var ry = 0.0

    private func send() { model.web.setVirtual(mask: mask, lx, ly, rx, ry) }

    private func set(_ bit: Int, _ on: Bool) {
        let m = 1 << bit
        let new = on ? (mask | m) : (mask & ~m)
        if new != mask {
            mask = new
            if on { model.tick() }
            send()
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Left side
                HStack(spacing: 0) {
                    VStack(spacing: 18) {
                        HStack(spacing: 10) {
                            PadButton(label: "LT", w: 58, h: 34) { set(6, $0) }
                            PadButton(label: "LB", w: 58, h: 34) { set(4, $0) }
                        }
                        StickView { x, y in lx = x; ly = y; send() } onPress: { set(10, $0) }
                        DPad { set(12, $0.up); set(13, $0.down); set(14, $0.left); set(15, $0.right) }
                    }
                    Spacer()
                    VStack(spacing: 18) {
                        HStack(spacing: 10) {
                            PadButton(label: "RB", w: 58, h: 34) { set(5, $0) }
                            PadButton(label: "RT", w: 58, h: 34) { set(7, $0) }
                        }
                        FaceButtons { bit, on in set(bit, on) }
                        StickView { x, y in rx = x; ry = y; send() } onPress: { set(11, $0) }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 12)

                // Center buttons
                VStack {
                    Spacer()
                    HStack(spacing: 14) {
                        PadButton(label: "View", w: 52, h: 28) { set(8, $0) }
                        PadButton(label: "Menu", w: 52, h: 28) { set(9, $0) }
                    }
                    .padding(.bottom, 10)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }
}

private struct PadButton: View {
    let label: String
    let w: CGFloat
    let h: CGFloat
    let onChange: (Bool) -> Void
    @State private var down = false

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .heavy))
            .frame(width: w, height: h)
            .background(Capsule().fill(down ? Color.white.opacity(0.6) : Color.white.opacity(0.22)))
            .overlay(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 1))
            .foregroundStyle(.white)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; onChange(true) } }
                .onEnded { _ in down = false; onChange(false) })
    }
}

private struct FaceButtons: View {
    let onChange: (Int, Bool) -> Void
    var body: some View {
        ZStack {
            face("Y", 3, .yellow).offset(y: -40)
            face("A", 0, .green).offset(y: 40)
            face("X", 2, .blue).offset(x: -40)
            face("B", 1, .red).offset(x: 40)
        }
        .frame(width: 130, height: 130)
    }

    private func face(_ t: String, _ bit: Int, _ c: Color) -> some View {
        FaceButton(label: t, color: c) { onChange(bit, $0) }
    }
}

private struct FaceButton: View {
    let label: String
    let color: Color
    let onChange: (Bool) -> Void
    @State private var down = false

    var body: some View {
        Text(label)
            .font(.system(size: 18, weight: .heavy))
            .frame(width: 50, height: 50)
            .background(Circle().fill(color.opacity(down ? 0.9 : 0.4)))
            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1.5))
            .foregroundStyle(.white)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; onChange(true) } }
                .onEnded { _ in down = false; onChange(false) })
    }
}

private struct DPad: View {
    struct State { var up = false, down = false, left = false, right = false }
    let onChange: (State) -> Void
    @SwiftUI.State private var s = State()

    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.14))
            Image(systemName: "plus").font(.system(size: 40, weight: .bold)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(width: 100, height: 100)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                let dx = g.location.x - 50, dy = g.location.y - 50
                var n = State()
                if hypot(dx, dy) > 12 {
                    n.right = dx > 18 && abs(dx) >= abs(dy) * 0.5
                    n.left = dx < -18 && abs(dx) >= abs(dy) * 0.5
                    n.down = dy > 18 && abs(dy) >= abs(dx) * 0.5
                    n.up = dy < -18 && abs(dy) >= abs(dx) * 0.5
                }
                if n.up != s.up || n.down != s.down || n.left != s.left || n.right != s.right {
                    s = n; onChange(n)
                }
            }
            .onEnded { _ in s = State(); onChange(s) })
    }
}

private struct StickView: View {
    let onMove: (Double, Double) -> Void
    let onPress: (Bool) -> Void
    @State private var offset = CGSize.zero
    @State private var pressed = false
    private let radius: CGFloat = 38

    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.12))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
            Circle().fill(Color.white.opacity(pressed ? 0.7 : 0.4))
                .frame(width: 52, height: 52)
                .offset(offset)
        }
        .frame(width: 100, height: 100)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                let dx = g.location.x - 50, dy = g.location.y - 50
                let d = hypot(dx, dy)
                let k = d > radius ? radius / d : 1
                offset = CGSize(width: dx * k, height: dy * k)
                onMove(Double(offset.width / radius), Double(offset.height / radius))
            }
            .onEnded { _ in
                offset = .zero
                onMove(0, 0)
            })
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            // Double-tap clicks the stick (L3 / R3).
            pressed = true; onPress(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { pressed = false; onPress(false) }
        })
    }
}

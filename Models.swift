import SwiftUI

enum Fit: String, Codable, CaseIterable {
    case contain, cover, fill
    var label: String {
        switch self {
        case .contain: return "Fit (letterbox)"
        case .cover: return "Fill (crop)"
        case .fill: return "Stretch"
        }
    }
}

struct Settings: Codable, Equatable {
    // Video
    var brightness = 1.0
    var contrast = 1.0
    var saturation = 1.0
    var sharpen = false
    var fit: Fit = .contain
    // HUD / touch
    var showStats = true
    var virtualPad = false
    var padOpacity = 0.55
    // Input
    var swapAB = false
    var invertRY = false
    var deadzone = 0.08
    // Feedback
    var haptics = true
    var rumbleToPhone = true
    // App
    var keepAwake = true
    var desktopLayout = false
    var accent = 0
}

struct Shortcut: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var url: String
    var symbol: String = "gamecontroller.fill"
    var isDefault = false
}

struct StreamStats: Equatable {
    var fps: Double = 0
    var mbps: Double = 0
    var lossPct: Double = 0
    var rttMs: Double = 0
    var jitterMs: Double = 0
    var decodeMs: Double = 0
    var width: Int = 0
    var height: Int = 0
    var dropped: Int = 0
}

enum Palette {
    static let accents: [(name: String, color: Color)] = [
        ("Xbox Green", Color(red: 0.06, green: 0.62, blue: 0.20)),
        ("Cyan", Color(red: 0.10, green: 0.70, blue: 0.90)),
        ("Violet", Color(red: 0.55, green: 0.38, blue: 0.95)),
        ("Amber", Color(red: 0.98, green: 0.62, blue: 0.10)),
        ("Pink", Color(red: 0.95, green: 0.30, blue: 0.55)),
    ]
}

/// One row in the controller-navigable menu.
struct MenuRow: Identifiable {
    enum Kind {
        case action(() -> Void)
        case toggle(Binding<Bool>)
        case slider(Binding<Double>, ClosedRange<Double>, Double)
        case cycle(String, () -> Void, () -> Void)
    }
    let id: String
    let title: String
    let symbol: String
    let kind: Kind
}

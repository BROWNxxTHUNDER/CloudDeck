import SwiftUI
import Combine
import AVFoundation
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .allButUpsideDown
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask
    }
}

/// Reports success/failure of saving a screenshot to Photos.
final class ImageSaver: NSObject {
    var done: ((Bool) -> Void)?
    func save(_ image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(finished(_:error:context:)), nil)
    }
    @objc private func finished(_ image: UIImage, error: NSError?, context: UnsafeRawPointer) {
        done?(error == nil)
    }
}

enum Screen { case launcher, stream }

final class AppModel: ObservableObject {
    static let homeURL = "https://www.xbox.com/play"
    private static let continueID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!

    @Published var screen: Screen = .launcher {
        didSet { if screen != oldValue { updateIdle(); applySettings() } }
    }
    @Published var settings: Settings {
        didSet { guard settings != oldValue else { return }; persist(); applySettings() }
    }
    @Published var shortcuts: [Shortcut]
    @Published var stats = StreamStats()
    @Published var live = false
    @Published var showOverlay = false {
        didSet {
            guard showOverlay != oldValue else { return }
            menuFocus = 0
            applySettings()   // mutes the game's input while the menu is open
        }
    }
    @Published var menuFocus = 0
    @Published var launcherFocus = 0
    @Published var toastText: String?
    @Published var sessionStart: Date?
    @Published var currentURL = ""
    @Published var currentTitle = ""
    @Published var lastURL: String?

    let web = WebController()
    let controllers = ControllerManager()
    private var bag = Set<AnyCancellable>()
    private var toastWork: DispatchWorkItem?
    private let saver = ImageSaver()
    private let defaults = UserDefaults.standard

    var accent: Color { Palette.accents[min(settings.accent, Palette.accents.count - 1)].color }

    // MARK: Init

    init() {
        if let d = defaults.data(forKey: "settings"),
           let s = try? JSONDecoder().decode(Settings.self, from: d) {
            settings = s
        } else {
            settings = Settings()
        }
        let custom: [Shortcut]
        if let d = defaults.data(forKey: "shortcuts"),
           let s = try? JSONDecoder().decode([Shortcut].self, from: d) {
            custom = s
        } else {
            custom = []
        }
        shortcuts = Self.defaultShortcuts + custom
        lastURL = defaults.string(forKey: "lastURL")

        web.onMessage = { [weak self] m in self?.onWeb(m) }
        controllers.nav.sink { [weak self] e in self?.handle(e) }.store(in: &bag)
        controllers.combo.sink { [weak self] in
            guard let self = self, self.screen == .stream else { return }
            self.showOverlay.toggle()
        }.store(in: &bag)
        controllers.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)

        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            let t = ProcessInfo.processInfo.thermalState
            if t == .serious || t == .critical {
                self?.toast("Phone is running hot. Turn off sharpen or lower brightness.")
            }
        }

        UIDevice.current.isBatteryMonitoringEnabled = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        applySettings()
    }

    static var defaultShortcuts: [Shortcut] {
        [
            Shortcut(title: "Xbox Cloud Gaming", url: homeURL, symbol: "house.fill", isDefault: true),
            Shortcut(title: "Game Pass Catalog", url: "https://www.xbox.com/xbox-game-pass/games",
                     symbol: "square.grid.2x2.fill", isDefault: true),
            Shortcut(title: "Microsoft Account", url: "https://account.microsoft.com",
                     symbol: "person.crop.circle.fill", isDefault: true),
        ]
    }

    // MARK: Persistence

    private func persist() {
        if let d = try? JSONEncoder().encode(settings) { defaults.set(d, forKey: "settings") }
        let custom = shortcuts.filter { !$0.isDefault }
        if let d = try? JSONEncoder().encode(custom) { defaults.set(d, forKey: "shortcuts") }
        defaults.set(lastURL, forKey: "lastURL")
    }

    // MARK: Applying settings to the web view / system

    func applySettings() {
        web.setDesktopLayout(settings.desktopLayout)
        web.setConfig([
            "swapAB": settings.swapAB,
            "deadzone": settings.deadzone,
            "invertRY": settings.invertRY,
            "mute": showOverlay,
            "vpad": settings.virtualPad && screen == .stream,
            "fit": settings.fit.rawValue,
            "br": settings.brightness,
            "co": settings.contrast,
            "sa": settings.saturation,
            "sharp": settings.sharpen,
        ])
    }

    private func updateIdle() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake && screen == .stream
    }

    func setOrientation(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.mask = mask
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    // MARK: Navigation between screens

    func launch(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        web.load(url)
        showOverlay = false
        screen = .stream
        setOrientation(.landscape)
        updateIdle()
    }

    func exitToLauncher() {
        web.blank()
        showOverlay = false
        live = false
        sessionStart = nil
        stats = StreamStats()
        screen = .launcher
        setOrientation(.allButUpsideDown)
        updateIdle()
    }

    func handleOpen(_ url: URL) {
        guard url.scheme == "clouddeck" else { return }
        if url.host == "home" { launch(Self.homeURL); return }
        if url.host == "launch",
           let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let target = items.first(where: { $0.name == "url" })?.value,
           target.hasPrefix("https://") {
            launch(target)
        }
    }

    // MARK: Messages from the page

    private func onWeb(_ m: [String: Any]) {
        func num(_ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
        switch m["t"] as? String {
        case "stats":
            var s = stats
            if let v = num("fps") { s.fps = v }
            if let v = num("mbps") { s.mbps = v }
            if let v = num("loss") { s.lossPct = max(0, v) }
            if let v = num("rtt") { s.rttMs = v }
            if let v = num("jitter") { s.jitterMs = v }
            if let v = num("decode") { s.decodeMs = v }
            if let v = num("w") { s.width = Int(v) }
            if let v = num("h") { s.height = Int(v) }
            if let v = num("dropped") { s.dropped = Int(v) }
            stats = s
        case "state":
            let isLive = (m["live"] as? Bool) ?? false
            guard isLive != live else { return }
            live = isLive
            if isLive {
                sessionStart = Date()
                if settings.haptics { controllers.tick() }
            } else {
                sessionStart = nil
                stats = StreamStats()
            }
        case "url":
            currentURL = (m["u"] as? String) ?? ""
            currentTitle = (m["title"] as? String) ?? ""
            if screen == .stream, currentURL.hasPrefix("https://www.xbox.com/play"),
               currentURL != Self.homeURL, currentURL != Self.homeURL + "/" {
                lastURL = currentURL
                persist()
            }
        case "shot":
            guard let d = m["d"] as? String, let comma = d.firstIndex(of: ","),
                  let data = Data(base64Encoded: String(d[d.index(after: comma)...])),
                  let img = UIImage(data: data) else { toast("Screenshot failed"); return }
            saver.done = { [weak self] ok in
                self?.toast(ok ? "Screenshot saved to Photos" : "Couldn't save. Allow Photos access in Settings.")
            }
            saver.save(img)
        case "toast":
            if let t = m["m"] as? String { toast(t) }
        case "rumble":
            controllers.rumble(strong: Float(num("s") ?? 0), weak: Float(num("w") ?? 0),
                               duration: (num("d") ?? 0) / 1000,
                               toPhone: settings.rumbleToPhone)
        default:
            break
        }
    }

    func toast(_ text: String) {
        toastText = text
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.toastText = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: w)
    }

    func tick() { if settings.haptics { controllers.tick() } }

    // MARK: Launcher items

    var launcherItems: [Shortcut] {
        var items = shortcuts
        if let last = lastURL {
            items.insert(Shortcut(id: Self.continueID, title: "Continue",
                                  url: last, symbol: "play.circle.fill", isDefault: true), at: 0)
        }
        return items
    }

    func saveCurrentShortcut() {
        guard currentURL.hasPrefix("https://www.xbox.com/play"), currentURL != Self.homeURL else {
            toast("Open a game's page first")
            return
        }
        guard !shortcuts.contains(where: { $0.url == currentURL }) else { toast("Already saved"); return }
        var title = currentTitle.components(separatedBy: " | ").first ?? ""
        title = title.replacingOccurrences(of: "Play ", with: "", options: .anchored)
        if title.trimmingCharacters(in: .whitespaces).isEmpty { title = "Saved game" }
        shortcuts.append(Shortcut(title: title, url: currentURL, symbol: "star.fill"))
        persist()
        toast("Saved \(title)")
    }

    func remove(_ s: Shortcut) {
        guard !s.isDefault else { return }
        shortcuts.removeAll { $0.id == s.id }
        launcherFocus = min(launcherFocus, max(0, launcherItems.count - 1))
        persist()
    }

    // MARK: Controller navigation

    private func handle(_ e: NavEvent) {
        if showOverlay { handleMenu(e); return }
        guard screen == .launcher else { return }
        let items = launcherItems
        guard !items.isEmpty else { return }
        launcherFocus = min(max(launcherFocus, 0), items.count - 1)
        let cols = 3
        let before = launcherFocus
        switch e {
        case .left: if launcherFocus % cols != 0 { launcherFocus -= 1 }
        case .right: if launcherFocus % cols != cols - 1, launcherFocus + 1 < items.count { launcherFocus += 1 }
        case .up: if launcherFocus - cols >= 0 { launcherFocus -= cols }
        case .down: if launcherFocus + cols < items.count { launcherFocus += cols }
        case .select: launch(items[launcherFocus].url)
        case .y: remove(items[launcherFocus]); tick()
        case .menu, .x: showOverlay = true
        default: break
        }
        if before != launcherFocus { tick() }
    }

    private func handleMenu(_ e: NavEvent) {
        let rows = menuRows()
        guard !rows.isEmpty else { return }
        menuFocus = min(max(menuFocus, 0), rows.count - 1)
        switch e {
        case .up: if menuFocus > 0 { menuFocus -= 1; tick() }
        case .down: if menuFocus < rows.count - 1 { menuFocus += 1; tick() }
        case .left: adjust(rows[menuFocus], -1)
        case .right: adjust(rows[menuFocus], 1)
        case .select: activate(rows[menuFocus])
        case .back, .menu: showOverlay = false
        default: break
        }
    }

    func activate(_ row: MenuRow) {
        tick()
        switch row.kind {
        case .action(let f): f()
        case .toggle(let b): b.wrappedValue.toggle()
        case .cycle(_, let next, _): next()
        case .slider: break
        }
    }

    func adjust(_ row: MenuRow, _ dir: Int) {
        switch row.kind {
        case .toggle(let b): b.wrappedValue = dir > 0
        case .cycle(_, let next, let prev): dir > 0 ? next() : prev()
        case .slider(let b, let range, let step):
            let v = min(max(b.wrappedValue + Double(dir) * step, range.lowerBound), range.upperBound)
            b.wrappedValue = (v * 1000).rounded() / 1000
        case .action: break
        }
    }

    // MARK: Menu content (shared by the in-stream overlay and launcher settings)

    private func bind<T>(_ kp: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: kp] }, set: { self.settings[keyPath: kp] = $0 })
    }

    func menuRows() -> [MenuRow] {
        var r: [MenuRow] = []
        let inStream = screen == .stream

        if inStream {
            r.append(MenuRow(id: "resume", title: "Resume game", symbol: "play.fill",
                             kind: .action { self.showOverlay = false }))
            r.append(MenuRow(id: "shot", title: "Take screenshot", symbol: "camera.fill",
                             kind: .action {
                                 self.showOverlay = false
                                 DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.web.screenshot() }
                             }))
            r.append(MenuRow(id: "save", title: "Save this game to launcher", symbol: "star.fill",
                             kind: .action { self.saveCurrentShortcut() }))
            r.append(MenuRow(id: "stats", title: "Stats HUD", symbol: "chart.xyaxis.line",
                             kind: .toggle(bind(\.showStats))))
            r.append(MenuRow(id: "vpad", title: "Touch controller", symbol: "gamecontroller",
                             kind: .toggle(bind(\.virtualPad))))
            r.append(MenuRow(id: "padop", title: "Touch controller opacity", symbol: "circle.lefthalf.filled",
                             kind: .slider(bind(\.padOpacity), 0.2...1.0, 0.05)))
            r.append(MenuRow(id: "br", title: "Brightness", symbol: "sun.max.fill",
                             kind: .slider(bind(\.brightness), 0.6...1.6, 0.05)))
            r.append(MenuRow(id: "co", title: "Contrast", symbol: "circle.righthalf.filled",
                             kind: .slider(bind(\.contrast), 0.6...1.6, 0.05)))
            r.append(MenuRow(id: "sa", title: "Saturation", symbol: "drop.fill",
                             kind: .slider(bind(\.saturation), 0.0...2.0, 0.05)))
            r.append(MenuRow(id: "sharp", title: "Sharpen (uses more GPU)", symbol: "sparkles",
                             kind: .toggle(bind(\.sharpen))))
            let fits = Fit.allCases
            let idx = fits.firstIndex(of: settings.fit) ?? 0
            r.append(MenuRow(id: "fit", title: "Video size", symbol: "aspectratio.fill",
                             kind: .cycle(settings.fit.label,
                                          { self.settings.fit = fits[(idx + 1) % fits.count] },
                                          { self.settings.fit = fits[(idx + fits.count - 1) % fits.count] })))
            r.append(MenuRow(id: "swap", title: "Swap A and B", symbol: "arrow.left.arrow.right",
                             kind: .toggle(bind(\.swapAB))))
            r.append(MenuRow(id: "invert", title: "Invert right stick Y", symbol: "arrow.up.arrow.down",
                             kind: .toggle(bind(\.invertRY))))
            r.append(MenuRow(id: "dz", title: "Stick deadzone", symbol: "scope",
                             kind: .slider(bind(\.deadzone), 0.0...0.4, 0.02)))
            r.append(MenuRow(id: "rumble", title: "Rumble on phone (no controller)", symbol: "iphone.radiowaves.left.and.right",
                             kind: .toggle(bind(\.rumbleToPhone))))
            r.append(MenuRow(id: "reload", title: "Reload page", symbol: "arrow.clockwise",
                             kind: .action { self.showOverlay = false; self.web.reload() }))
        }

        r.append(MenuRow(id: "haptics", title: "Menu haptics", symbol: "waveform",
                         kind: .toggle(bind(\.haptics))))
        r.append(MenuRow(id: "awake", title: "Keep screen awake while streaming", symbol: "bolt.fill",
                         kind: .toggle(bind(\.keepAwake))))
        r.append(MenuRow(id: "desktop", title: "Desktop site layout", symbol: "desktopcomputer",
                         kind: .toggle(bind(\.desktopLayout))))
        let n = Palette.accents.count
        r.append(MenuRow(id: "accent", title: "Accent color", symbol: "paintpalette.fill",
                         kind: .cycle(Palette.accents[settings.accent % n].name,
                                      { self.settings.accent = (self.settings.accent + 1) % n },
                                      { self.settings.accent = (self.settings.accent + n - 1) % n })))

        if inStream {
            r.append(MenuRow(id: "exit", title: "Exit to launcher", symbol: "rectangle.portrait.and.arrow.right",
                             kind: .action { self.exitToLauncher() }))
        } else {
            r.append(MenuRow(id: "signout", title: "Sign out and clear web data", symbol: "person.crop.circle.badge.xmark",
                             kind: .action {
                                 self.web.clearWebsiteData { self.toast("Signed out and cleared") }
                             }))
            r.append(MenuRow(id: "close", title: "Close", symbol: "xmark",
                             kind: .action { self.showOverlay = false }))
        }
        return r
    }
}

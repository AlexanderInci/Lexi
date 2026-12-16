import AppKit
import SwiftUI

// Scenen: Lexi:s ansikte. Ett helskärmsfönster med ett levande partikelklot som visar
// om Lexi lyssnar, hör dig, tänker eller talar, och som rör sig med ljudet.

/// Läget som animationen visar.
enum StageMode: String {
    case starting, waiting, listening, hearing, thinking, speaking

    var label: String {
        switch self {
        case .starting: return "STARTAR"
        case .waiting: return L("VILOLÄGE", "RESTING")
        case .listening: return "LYSSNAR"
        case .hearing: return "HÖR DIG"
        case .thinking: return "TÄNKER"
        case .speaking: return "TALAR"
        }
    }
}

/// Delat tillstånd mellan röstslingan (bakgrundstrådar) och animationen (huvudtråden).
final class Stage: ObservableObject, @unchecked Sendable {
    static let shared = Stage()

    @Published private(set) var mode: StageMode = .starting
    @Published private(set) var heard = ""
    @Published private(set) var said = ""

    // Ljudnivån ändras upp till 60 gånger i sekunden, så den publiceras inte till SwiftUI
    // utan läses direkt av animationen varje bildruta.
    private let lock = NSLock()
    private var _level: Float = 0
    var level: Float { lock.lock(); defer { lock.unlock() }; return _level }

    func setLevel(_ value: Float) {
        lock.lock(); _level = max(0, min(1, value)); lock.unlock()
    }

    func set(_ mode: StageMode) {
        DispatchQueue.main.async {
            if self.mode != mode { self.mode = mode }
            if mode == .listening || mode == .waiting { self.heard = "" }
        }
        if mode != .speaking && mode != .hearing && mode != .waiting && mode != .listening { setLevel(0) }
    }

    /// För förhandsbilder: sätt allt direkt (på huvudtråden).
    func preview(_ mode: StageMode, heard: String = "", said: String = "", level: Float = 0) {
        self.mode = mode; self.heard = heard; self.said = said; setLevel(level)
    }

    func hearing(_ text: String) {
        DispatchQueue.main.async {
            // I väntläget visas bara tal som innehåller "Lexi": annat prat är inte till Lexi.
            if self.mode == .waiting {
                guard WakeWord.contains(text) else { return }
                self.mode = .hearing
            }
            self.heard = text
            if !text.isEmpty && self.mode == .listening { self.mode = .hearing }
        }
    }

    func speaking(_ text: String) {
        DispatchQueue.main.async {
            self.said = text
            self.mode = .speaking
        }
    }

    /// Mikrofonens ljudnivå i decibel omräknad till 0–1.
    static func level(fromRMS rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return max(0, min(1, (db + 55) / 45))
    }
}

// MARK: - Fönstret

final class StageWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {  // Esc: dölj, Lexi fortsätter lyssna
            StageController.shared.hide()
        } else {
            super.keyDown(with: event)
        }
    }
}

@MainActor
final class StageController: NSObject, NSMenuDelegate {
    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated { loginMenuItem?.state = LoginItem.isOn ? .on : .off }
    }

    static let shared = StageController()
    private var window: StageWindow?
    private var statusItem: NSStatusItem?

    /// Tar över skärmen. Anropas på huvudtråden innan appen börjar köra.
    func show() {
        if window == nil { build() }
        // Skärmen där muspekaren är, dit användaren tittar. Annars huvudskärmen.
        let mouse = NSEvent.mouseLocation
        guard let window,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        window.setFrame(screen.frame, display: true)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
    }

    /// Ta tillbaka tangentbordet efter en uppgift, om animationen visas.
    func refocus() {
        guard let window, window.isVisible else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Från bakgrundstrådar: dölj eller visa, t.ex. medan användaren ger tillstånd i Systeminställningar.
    nonisolated static func setVisible(_ visible: Bool) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { visible ? StageController.shared.show() : StageController.shared.hide() }
        }
    }

    nonisolated static func refocusSoon() {
        DispatchQueue.main.async { MainActor.assumeIsolated { StageController.shared.refocus() } }
    }

    func hide() {
        window?.orderOut(nil)
        NSApp.presentationOptions = []
    }

    private var loginMenuItem: NSMenuItem?

    @objc private func showFromMenu() { show() }

    @objc private func toggleLogin() {
        let on = !LoginItem.isOn
        let message = LoginItem.set(on)
        print("Lexi: \(message)")
    }

    @objc private func openLog() {
        let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Lexi/lexi.log")
        if FileManager.default.fileExists(atPath: log.path) {
            hide()  // annars ligger animationen över loggen
            NSWorkspace.shared.open(log)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func uninstall() { Uninstall.fromMenu() }

    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lang = Lang(rawValue: raw), lang != Prefs.language else { return }
        switchFromMenu { Prefs.change(language: lang) }
    }

    @objc private func chooseVoice(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let gender = Gender(rawValue: raw), gender != Prefs.gender else { return }
        switchFromMenu { Prefs.change(gender: gender) }
    }

    /// Hämtar rösten om den saknas (kan ta en halv minut) och startar sedan om Lexi.
    private func switchFromMenu(_ change: @escaping @Sendable () -> String) {
        Task.detached {
            let message = change()
            print("Lexi: \(message)")
            Prefs.restart()
        }
    }

    private func build() {
        let frame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = StageWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        // Ovanför alla vanliga program, så att det Lexi gör sker i bakgrunden. Under systemets
        // egna dialogrutor, så att frågor om tillstånd fortfarande syns.
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: StageView(stage: Stage.shared))
        self.window = window

        // Menyradsikon: visa Lexi igen efter Esc, start vid inloggning, loggen och avsluta.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: "Lexi")
        let menu = NSMenu()
        menu.delegate = self
        let version = menu.addItem(withTitle: "Lexi version \(Release.current)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Visa Lexi", "Show Lexi"), action: #selector(showFromMenu), keyEquivalent: "").target = self
        menu.addItem(.separator())
        // Språk och röst: en bock vid det valda. Ett byte startar om Lexi.
        let languageMenu = NSMenu()
        for lang in Lang.allCases {
            let entry = languageMenu.addItem(withTitle: lang == .sv ? "Svenska" : "English", action: #selector(chooseLanguage(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = lang.rawValue
            entry.state = Prefs.language == lang ? .on : .off
        }
        menu.addItem(withTitle: L("Språk", "Language"), action: nil, keyEquivalent: "").submenu = languageMenu
        let voiceMenu = NSMenu()
        for gender in Gender.allCases {
            let title = gender == .female ? L("Kvinnlig röst", "Female voice") : L("Manlig röst", "Male voice")
            let entry = voiceMenu.addItem(withTitle: title, action: #selector(chooseVoice(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = gender.rawValue
            entry.state = Prefs.gender == gender ? .on : .off
        }
        menu.addItem(withTitle: L("Röst", "Voice"), action: nil, keyEquivalent: "").submenu = voiceMenu
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: L("Starta Lexi vid inloggning", "Open Lexi at login"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        loginMenuItem = login
        menu.addItem(withTitle: L("Visa loggen", "Show log"), action: #selector(openLog), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Avinstallera Lexi…", "Uninstall Lexi…"), action: #selector(uninstall), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Avsluta Lexi", "Quit Lexi"), action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
    }
}

// MARK: - Animationen

struct StageView: View {
    @ObservedObject var stage: Stage
    @State var renderer = OrbRenderer()
    @ObservedObject var board = Board.shared

    var body: some View {
        ZStack {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    renderer.draw(in: &context, size: size,
                                  time: timeline.date.timeIntervalSinceReferenceDate,
                                  mode: stage.mode, level: stage.level)
                }
            }
            .ignoresSafeArea()
            .opacity(board.frame == nil ? 1 : 0.3)

            // Tavlan: Lexi visar hur hon räknar.
            if let frame = board.frame {
                BoardView(frame: frame)
                    .padding(.bottom, 120)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            VStack {
                header
                Spacer()
                subtitles
            }
            .padding(48)
        }
        .background(Color.black)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Spacer()
            HStack(spacing: 10) {
                PulseDot(color: renderer.palette(for: stage.mode).0)
                Text(stage.mode.label)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .tracking(3)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(.white.opacity(0.06)))
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
        }
    }

    private var subtitles: some View {
        VStack(spacing: 14) {
            if !stage.heard.isEmpty && stage.mode != .speaking {
                Text("”\(stage.heard)”")
                    .font(.system(size: 22, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .transition(.opacity)
            }
            if stage.mode == .speaking && !stage.said.isEmpty {
                Text(stage.said)
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .transition(.opacity)
            }
            Text(L("Nämn ”Lexi” var som helst i meningen  ·  Esc döljer  ·  ”Lexi, hej då” avslutar",
                   "Mention ”Lexi” anywhere in a sentence  ·  Esc hides  ·  ”Lexi, goodbye” quits"))
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.28))
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 1000)
        .animation(.easeInOut(duration: 0.3), value: stage.mode)
        .animation(.easeInOut(duration: 0.2), value: stage.heard)
    }
}

private struct PulseDot: View {
    let color: Color
    @State private var on = false
    var body: some View {
        Circle().fill(color)
            .frame(width: 8, height: 8)
            .shadow(color: color, radius: on ? 8 : 2)
            .opacity(on ? 1 : 0.5)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { on = true } }
    }
}

/// Ritar partikelklotet. En klass, så att utjämning och vågor kan leva mellan bildrutorna.
final class OrbRenderer {
    private struct Point { var x, y, z: Double }
    private struct Ripple { let born: Double; let strength: Double }

    private let points: [Point]
    private let dust: [(x: Double, y: Double, speed: Double, size: Double)]
    private var ripples: [Ripple] = []
    private var lastRipple = 0.0
    private var smoothLevel = 0.0
    private var spin = 0.0
    private var lastTime: Double?
    private var colorA = SIMD3<Double>(0.2, 0.4, 1.0)
    private var colorB = SIMD3<Double>(0.3, 0.8, 1.0)
    /// Klotets storlek i förhållande till den kortaste sidan.
    var sizeFactor = 0.22
    /// Storlek på partiklar och linjer (större för ikonen, så att den syns även liten).
    var pointScale = 1.0

    init(count: Int = 1400) {
        // Jämnt fördelade punkter på ett klot (Fibonacci-spiral).
        let golden = Double.pi * (3 - 5.0.squareRoot())
        points = (0..<count).map { i in
            let y = 1 - 2 * (Double(i) + 0.5) / Double(count)
            let r = (1 - y * y).squareRoot()
            let phi = Double(i) * golden
            return Point(x: cos(phi) * r, y: y, z: sin(phi) * r)
        }
        var seed: UInt64 = 42
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 31)
        }
        dust = (0..<180).map { _ in (random(), random(), 0.002 + random() * 0.01, 0.5 + random() * 1.5) }
    }

    /// Hoppa direkt till ett läge, utan utjämning (för förhandsbilder).
    func prime(_ mode: StageMode, level: Float, time: Double) {
        (colorA, colorB) = colors(for: mode)
        smoothLevel = Double(level)
        lastTime = time
        for i in 0..<4 { ripples.append(Ripple(born: time - Double(i) * 0.5, strength: max(0.4, Double(level)))) }
    }

    func palette(for mode: StageMode) -> (Color, Color) {
        let (a, b) = colors(for: mode)
        return (Color(red: b.x, green: b.y, blue: b.z), Color(red: a.x, green: a.y, blue: a.z))
    }

    private func colors(for mode: StageMode) -> (SIMD3<Double>, SIMD3<Double>) {
        switch mode {
        case .starting: return ([0.15, 0.25, 0.6], [0.35, 0.5, 0.9])
        case .waiting: return ([0.1, 0.2, 0.55], [0.25, 0.5, 0.85])
        case .listening: return ([0.15, 0.35, 1.0], [0.25, 0.9, 1.0])
        case .hearing: return ([0.3, 0.6, 1.0], [0.75, 1.0, 1.0])
        case .thinking: return ([0.55, 0.2, 1.0], [1.0, 0.35, 0.8])
        case .speaking: return ([1.0, 0.45, 0.15], [1.0, 0.85, 0.45])
        }
    }

    func draw(in context: inout GraphicsContext, size: CGSize, time t: Double, mode: StageMode, level: Float) {
        let dt = min(0.05, max(0, t - (lastTime ?? t)))
        lastTime = t

        // Utjämna ljudnivå och färger så att allt glider i stället för att hoppa.
        let target = Double(level)
        smoothLevel += (target - smoothLevel) * (target > smoothLevel ? 0.45 : 0.12)
        let (ta, tb) = colors(for: mode)
        let k = min(1, dt * 3)
        colorA += (ta - colorA) * k
        colorB += (tb - colorB) * k

        let spinSpeed: Double = mode == .thinking ? 1.4 : (mode == .speaking ? 0.55 : 0.25)
        spin += dt * spinSpeed

        // Vågor som sprids utåt när ljudet slår till.
        if smoothLevel > 0.35 && t - lastRipple > 0.22 {
            ripples.append(Ripple(born: t, strength: smoothLevel)); lastRipple = t
        } else if mode == .thinking && t - lastRipple > 0.6 {
            ripples.append(Ripple(born: t, strength: 0.5)); lastRipple = t
        }
        ripples.removeAll { t - $0.born > 2.4 }

        let center = CGPoint(x: size.width / 2, y: size.height / 2 - size.height * 0.02)
        let base = min(size.width, size.height) * sizeFactor
        let breathe = 1 + 0.025 * sin(t * 1.6)
        let radius = base * breathe * (1 + smoothLevel * 0.28)

        func rgb(_ c: SIMD3<Double>, _ alpha: Double) -> Color { Color(red: c.x, green: c.y, blue: c.z).opacity(alpha) }

        // Bakgrund: svag färgad dimma bakom klotet.
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [rgb(colorA, 0.22), rgb(colorA, 0.05), .black]),
                                           center: center, startRadius: 0, endRadius: max(size.width, size.height) * 0.65))

        // Stoft som sakta driver uppåt.
        for d in dust {
            let y = (d.y - t * d.speed).truncatingRemainder(dividingBy: 1)
            let yy = (y < 0 ? y + 1 : y) * size.height
            let flicker = 0.25 + 0.2 * sin(t * 2 + d.x * 40)
            context.fill(Path(ellipseIn: CGRect(x: d.x * size.width, y: yy, width: d.size, height: d.size)),
                         with: .color(rgb(colorB, flicker * 0.5)))
        }

        context.blendMode = .plusLighter

        // Glöd i mitten.
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius * 1.8, y: center.y - radius * 1.8,
                                            width: radius * 3.6, height: radius * 3.6)),
                     with: .radialGradient(Gradient(colors: [rgb(colorB, 0.35 + smoothLevel * 0.3), rgb(colorA, 0.08), .clear]),
                                           center: center, startRadius: 0, endRadius: radius * 1.8))

        // Vågor.
        for ripple in ripples {
            let age = (t - ripple.born) / 2.4
            let r = radius * (1.05 + age * 1.9)
            let alpha = (1 - age) * (1 - age) * 0.55 * ripple.strength
            context.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                           with: .color(rgb(colorB, alpha)), lineWidth: 1.5 + 2 * (1 - age))
        }

        // Banor runt klotet, lutade i olika vinklar.
        for i in 0..<3 {
            let tilt = 0.35 + Double(i) * 0.5
            let rot = spin * (0.6 + Double(i) * 0.25) + Double(i) * 2.1
            let rx = radius * (1.35 + Double(i) * 0.18)
            let ry = rx * (0.18 + 0.1 * sin(t * 0.3 + Double(i)))
            var path = Path()
            path.addEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt + rot * 0.15)
            context.stroke(path.applying(transform), with: .color(rgb(colorA, 0.18 + smoothLevel * 0.2)), lineWidth: pointScale)
            // En ljuspunkt som åker längs banan.
            let a = rot * 1.7
            let p = CGPoint(x: cos(a) * rx, y: sin(a) * ry).applying(transform)
            let dot = 6 * pointScale
            context.fill(Path(ellipseIn: CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)), with: .color(rgb(colorB, 0.9)))
        }

        // Partikelklotet i 3D.
        let ay = spin, ax = 0.35 * sin(t * 0.21) + 0.3
        let cy = cos(ay), sy = sin(ay), cx = cos(ax), sx = sin(ax)
        let wobble = mode == .thinking ? 0.12 : 0.06
        let focal = 3.2
        for p in points {
            // Organisk rörelse: ytan böljar, mer när ljudet är starkt.
            let n = sin(p.x * 4.1 + t * 2.3) * cos(p.z * 3.7 - t * 1.7) + sin(p.y * 5.3 + t * 1.1) * 0.5
            let r = 1 + wobble * n + smoothLevel * 0.35 * n
            var x = p.x * r, y = p.y * r, z = p.z * r
            // Rotera runt y-axeln och x-axeln.
            (x, z) = (x * cy + z * sy, -x * sy + z * cy)
            (y, z) = (y * cx - z * sx, y * sx + z * cx)
            let scale = focal / (focal - z)
            let depth = (z + 1.3) / 2.6  // 0 längst bak, 1 längst fram
            let px = center.x + x * radius * scale
            let py = center.y + y * radius * scale
            let s = (0.8 + 2.2 * depth) * (1 + smoothLevel * 0.6) * pointScale
            let c = colorA + (colorB - colorA) * depth
            context.fill(Path(ellipseIn: CGRect(x: px - s / 2, y: py - s / 2, width: s, height: s)),
                         with: .color(rgb(c, 0.15 + 0.85 * depth * depth)))
        }
    }
}

// MARK: - App-ikonen

/// Lexi:s ikon: samma klot som animationen, i en mörk macOS-ruta. Ritas med `Lexi --icon-png fil`.
struct IconView: View {
    let renderer: OrbRenderer

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.05, green: 0.07, blue: 0.16), .black],
                                     startPoint: .top, endPoint: .bottom))
            Canvas { context, size in
                renderer.draw(in: &context, size: size, time: 1000, mode: .listening, level: 0.55)
            }
            .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 3)
        }
        .frame(width: 824, height: 824)
        .frame(width: 1024, height: 1024)
    }
}

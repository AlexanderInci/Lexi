import AppKit
import Foundation

/// Nya program: när användaren öppnar ett program som går att styra med AppleScript och som Lexi
/// inte har frågat om förut, frågar Lexi med rösten om den får styra det. Vid ja visar macOS sin ruta.
/// Lexi frågar en gång per program, och bara när den inte är mitt i något.
enum AppWatcher {
    struct App: Equatable { let name: String; let bundle: String }

    private static let askedKey = "SAIAskedApps"
    private static let enabledKey = "SAIAskAboutNewApps"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var queue: [App] = []
    nonisolated(unsafe) private static var observer: NSObjectProtocol?

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    private static var asked: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: askedKey) ?? [])
    }

    static func markAsked(_ bundle: String) {
        var all = asked
        all.insert(bundle)
        UserDefaults.standard.set(Array(all), forKey: askedKey)
    }

    /// Börjar lyssna efter program som startar. Anropas på huvudtråden.
    static func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { note in
            guard enabled,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular,
                  let bundle = app.bundleIdentifier, bundle != Bundle.main.bundleIdentifier,
                  !asked.contains(bundle),
                  let url = app.bundleURL, isScriptable(url) else { return }
            let entry = App(name: app.localizedName ?? url.deletingPathExtension().lastPathComponent, bundle: bundle)
            lock.lock()
            if !queue.contains(entry) { queue.append(entry) }
            lock.unlock()
        }
    }

    /// Nästa program att fråga om, om något. Program som redan har ett svar i macOS hoppas över.
    static func next() -> App? {
        lock.lock(); defer { lock.unlock() }
        while !queue.isEmpty {
            let app = queue.removeFirst()
            switch Setup.automationStatus(bundle: app.bundle) {
            case .granted, .denied: markAsked(app.bundle)  // redan besvarat i macOS
            case .notAsked, .notRunning: return app
            }
        }
        return nil
    }

    /// Program som har ett AppleScript-gränssnitt. Övriga styrs redan via Tillgänglighet.
    private static func isScriptable(_ url: URL) -> Bool {
        guard let info = Bundle(url: url)?.infoDictionary else { return false }
        return (info["NSAppleScriptEnabled"] as? Bool) == true
            || (info["NSAppleScriptEnabled"] as? String)?.lowercased() == "yes"
            || info["OSAScriptingDefinition"] != nil
    }

    /// Visar macOS fråga om att få styra programmet. Blockerar tills användaren svarat.
    static func requestControl(of app: App) async -> Setup.AutomationStatus {
        await MainActor.run { StageController.setVisible(false) }  // macOS ruta får inte hamna bakom animationen
        let status = await Task.detached { Setup.automationStatus(bundle: app.bundle, ask: true) }.value
        await MainActor.run { StageController.setVisible(true) }
        markAsked(app.bundle)
        return status
    }

    /// "Lexi, sluta fråga om nya program" / "fråga om nya program igen".
    static var tool: Tool {
        Tool(name: "new_app_questions",
             description: "Slår på eller av att Lexi frågar om lov att styra nya program som användaren öppnar.",
             arguments: #"{"on": "ja eller nej"}"#,
             risky: false, speaksResult: true) { args in
            let on = !["nej", "av", "false", "0", "no"].contains((args["on"] ?? "ja").lowercased())
            enabled = on
            return on ? "Okej, jag frågar när du öppnar ett nytt program som jag kan styra."
                      : "Okej, jag slutar fråga om nya program. Säg till om du vill att jag börjar igen."
        }
    }
}

import ServiceManagement

/// Starta Lexi automatiskt när användaren loggar in, via macOS egen lista över inloggningsobjekt
/// (Systeminställningar > Allmänt > Inloggningsobjekt).
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Slår på eller av. Returnerar en mening att säga till användaren.
    @discardableResult
    static func set(_ on: Bool) -> String {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("  [inloggning] \(error.localizedDescription)")
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                return "Du behöver godkänna det i Systeminställningar. Jag har öppnat rätt ställe."
            }
            return on ? "Det gick inte att starta mig vid inloggning." : "Det gick inte att ändra det."
        }
        if on && SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return "Nästan klart. Godkänn Lexi under Inloggningsobjekt i Systeminställningar, som jag har öppnat."
        }
        return on ? "Klart. Jag startar nu automatiskt när du loggar in." : "Klart. Jag startar inte längre automatiskt."
    }

    static var tool: Tool {
        Tool(name: "start_at_login",
             description: "Slår på eller av att Lexi startar automatiskt när datorn startar eller användaren loggar in.",
             arguments: #"{"on": "ja eller nej"}"#,
             risky: false, speaksResult: true) { args in
            let value = (args["on"] ?? "ja").lowercased()
            return set(!["nej", "no", "false", "0", "av"].contains(value))
        }
    }
}

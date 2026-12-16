import AppKit
import Foundation

/// Uppdateringar: frågar en gång om dygnet om det finns en nyare version av Lexi.
///
/// Flödet läses från Info.plist-nyckeln `SUFeedURL` och har samma format som Sparkle
/// (en appcast i RSS), så att samma flöde fungerar när Sparkle byggs in för själva installationen.
/// Det här är Lexi:s enda anrop över nätet. Inget om användaren skickas: bara en vanlig hämtning av flödet.
enum Updater {
    struct Available {
        let version: String
        let downloadURL: URL?
        let notes: String?
    }

    /// Adressen till flödet, t.ex. https://github.com/…/releases/latest/download/appcast.xml.
    /// Tom tills Lexi läggs ut på nätet.
    static var feedURL: URL? {
        // Bara för test: SAI_FEED_URL=file:///…/appcast.xml
        if let test = ProcessInfo.processInfo.environment["SAI_FEED_URL"], let url = URL(string: test) { return url }
        guard let text = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              !text.isEmpty, let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }

    private static let lastCheckKey = "SAILastUpdateCheck"

    /// Dags att fråga igen? Högst en gång per dygn, så att Lexi inte stör eller använder nätet i onödan.
    static var isDue: Bool {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        return Date().timeIntervalSince1970 - last > 24 * 3600
    }

    /// Hämtar flödet och returnerar den nyaste versionen om den är nyare än den som körs.
    static func check() async throws -> Available? {
        guard let feedURL else { return nil }
        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Lexi/\(Release.current)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { return nil }  // filer (test) har ingen statuskod
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        let items = AppcastParser.parse(data)
        guard let newest = items.max(by: { Release.isNewer($1.version, than: $0.version) }),
              Release.isNewer(newest.version, than: Release.current) else { return nil }
        return newest
    }

    /// Meningen Lexi säger när det finns en ny version.
    static func question(for update: Available) -> String {
        if Prefs.language == .en {
            return "There's a new version of Lexi, \(Release.spokenVersion(update.version)). Do you want me to get it? Say yes or no."
        }
        var text = "Det finns en ny version av Lexi, \(Release.spokenVersion(update.version))."
        if let notes = update.notes, !notes.isEmpty { text += " Nytt: \(notes)" }
        return text + " Vill du att jag hämtar den? Säg ja eller nej."
    }

    /// Hämtar uppdateringen. Tills Sparkle är inbyggt öppnas nedladdningen så att användaren kan installera den.
    static func install(_ update: Available) -> String {
        guard let url = update.downloadURL, url.scheme == "https" else {
            return L("Jag hittar ingen nedladdning för den versionen.", "I can't find a download for that version.")
        }
        StageController.setVisible(false)  // annars ligger animationen över nedladdningen
        NSWorkspace.shared.open(url)
        return L("Jag har öppnat nedladdningen. Öppna filen och dra Lexi till Program, så startar jag om med den nya versionen.",
                 "I've opened the download. Open the file and drag Lexi to Applications, and I'll restart with the new version.")
    }

    /// Senast hittade uppdatering, som install_update hämtar.
    nonisolated(unsafe) static var pending: Available?

    /// Kör check() från ett vanligt (synkront) verktyg.
    static func checkBlocking() -> Result<Available?, Error> {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<Available?, Error> = .success(nil)
        Task.detached {
            do { result = .success(try await check()) } catch { result = .failure(error) }
            done.signal()
        }
        done.wait()
        return result
    }

    /// Verktyg: "finns det någon uppdatering?", "hämta uppdateringen" och "vilken version är du?".
    static var tools: [Tool] {
        [
            Tool(name: "check_for_updates",
                 description: "Kollar om det finns en nyare version av Lexi att hämta.",
                 arguments: "{}", risky: false, speaksResult: true) { _ in
                guard feedURL != nil else {
                    return "Jag kan inte söka efter uppdateringar än, eftersom Lexi inte finns att ladda ner på nätet ännu. Du kör version \(Release.spokenVersion(Release.current))."
                }
                switch checkBlocking() {
                case .failure:
                    return "Jag kom inte åt uppdateringarna just nu. Är datorn ansluten till internet?"
                case .success(nil):
                    return "Du har den senaste versionen, \(Release.spokenVersion(Release.current))."
                case .success(let update?):
                    pending = update
                    return "Det finns en ny version, \(Release.spokenVersion(update.version)). Säg hämta uppdateringen, så hämtar jag den."
                }
            },
            Tool(name: "install_update",
                 description: "Hämtar den nya versionen av Lexi som check_for_updates hittade.",
                 arguments: "{}", risky: true, speaksResult: true,
                 confirmation: { _ in
                     "Ska jag hämta Lexi version \(Release.spokenVersion(pending?.version ?? "")) nu? Säg ja eller nej."
                 },
                 precheck: { _, _ in
                     if pending == nil { throw ToolError("Jag har ingen ny version att hämta. Be mig kolla efter uppdateringar först.", asksUser: true) }
                 }) { _ in
                guard let update = pending else { return "Jag har ingen ny version att hämta." }
                return install(update)
            },
            Tool(name: "app_version",
                 description: "Berättar vilken version av Lexi som körs.",
                 arguments: "{}", risky: false, speaksResult: true) { _ in
                "Jag är Lexi version \(Release.spokenVersion(Release.current))."
            },
        ]
    }
}

/// Läser en Sparkle-appcast: varje <item> med version, nedladdning och en kort beskrivning.
private final class AppcastParser: NSObject, XMLParserDelegate {
    private var items: [Updater.Available] = []
    private var version: String?, url: URL?, notes = "", text = ""
    private var inItem = false

    static func parse(_ data: Data) -> [Updater.Available] {
        let delegate = AppcastParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "item" { inItem = true; version = nil; url = nil; notes = "" }
        if inItem && name == "enclosure" {
            url = attributes["url"].flatMap(URL.init(string:))
            version = version ?? attributes["sparkle:shortVersionString"] ?? attributes["sparkle:version"]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard inItem else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "sparkle:shortVersionString": version = value
        case "sai:spokenNotes": notes = value
        case "item":
            if let version { items.append(Updater.Available(version: version, downloadURL: url, notes: notes)) }
            inItem = false
        default: break
        }
    }
}

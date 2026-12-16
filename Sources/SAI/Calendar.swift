import EventKit
import Foundation

/// Kalender: skriver händelser i appen Kalender (macOS egen kalender, synkas med iCloud m.fl.).
/// SAI ber bara om att få *skriva* i kalendern, inte läsa den: minsta möjliga åtkomst.
enum CalendarWriter {
    private static let store = EKEventStore()

    /// Lägger in en händelse med en påminnelse när den börjar. Kastar ett fel som går att läsa upp.
    static func add(title: String, start: Date, minutes: Int = 60) throws {
        if SAIFolders.dryRun {
            print("  [torrkörning] kalender: \(title) \(start)")
            return
        }
        guard try hasAccess() else {
            throw ToolError("Jag har inte tillåtelse att skriva i Kalender. Slå på det i Systeminställningar under Integritet och säkerhet, Kalendrar.")
        }
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(TimeInterval(max(5, minutes) * 60))
        event.calendar = store.defaultCalendarForNewEvents
        event.addAlarm(EKAlarm(relativeOffset: 0))
        try store.save(event, span: .thisEvent)
    }

    /// Har SAI rätt att skriva? Frågar användaren första gången.
    private static func hasAccess() throws -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .writeOnly, .fullAccess:
            return true
        case .denied, .restricted:
            return false
        default:
            let done = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var granted = false
            store.requestWriteOnlyAccessToEvents { ok, _ in
                granted = ok
                done.signal()
            }
            // Användaren behöver tid att läsa frågan och klicka.
            _ = done.wait(timeout: .now() + 120)
            return granted
        }
    }
}

import Foundation

/// Avbrott: användaren sa "Lexi, avbryt" medan Lexi tänkte, eller uppgiften tog för lång tid.
/// Agenten och verktygen kollar flaggan och slutar så fort de kan.
enum Interrupt {
    enum Reason { case user, timeout }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var reason: Reason?

    static func reset() { lock.lock(); reason = nil; lock.unlock(); taskLimit = 90 }
    static func request(_ why: Reason) { lock.lock(); if reason == nil { reason = why }; lock.unlock() }
    static var current: Reason? { lock.lock(); defer { lock.unlock() }; return reason }
    static var requested: Bool { current != nil }

    /// Längsta tid en uppgift får ta innan Lexi ger upp och säger det.
    /// Den stora hjärnan får mer tid (sätts av agenten).
    nonisolated(unsafe) static var taskLimit: TimeInterval = 90
}

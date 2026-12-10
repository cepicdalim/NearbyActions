import Foundation

public enum Presence: String {
    case unknown, present, away
}

public struct PresenceEngine {
    public private(set) var presence: Presence = .unknown
    private var pending: Presence?
    private var pendingSince: Date?

    public init() {}

    public mutating func reset() {
        presence = .unknown
        cancelPending()
    }

    public mutating func cancelPending() {
        pending = nil
        pendingSince = nil
    }

    public mutating func update(signal: Double, threshold: Double, awayOffset: Double, returnOffset: Double, delay: TimeInterval, now: Date) -> Presence? {
        if presence == .unknown {
            presence = signal >= threshold ? .present : .away
            return nil
        }
        let candidate: Presence? = presence == .present
            ? (signal < threshold - awayOffset ? .away : nil)
            : (signal > threshold + returnOffset ? .present : nil)
        guard let candidate else {
            pending = nil
            pendingSince = nil
            return nil
        }
        if pending != candidate {
            pending = candidate
            pendingSince = now
        }
        guard let since = pendingSince, now.timeIntervalSince(since) >= delay else { return nil }
        presence = candidate
        pending = nil
        pendingSince = nil
        return candidate
    }
}
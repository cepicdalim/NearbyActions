import Foundation

public struct ActionCooldown {
    private var lastAction: (presence: Presence, time: Date)?
    public private(set) var pending: Presence?

    public init() {}

    public mutating func cancelPending() {
        pending = nil
    }

    public mutating func request(_ presence: Presence, now: Date, cooldown: TimeInterval) -> Bool {
        pending = nil
        if let lastAction, lastAction.presence != presence, now.timeIntervalSince(lastAction.time) < cooldown {
            pending = presence
            return false
        }
        return true
    }

    public mutating func ready(currentPresence: Presence, now: Date, cooldown: TimeInterval) -> Presence? {
        guard let pending else { return nil }
        guard pending == currentPresence else {
            self.pending = nil
            return nil
        }
        guard lastAction.map({ now.timeIntervalSince($0.time) >= cooldown }) ?? true else { return nil }
        self.pending = nil
        return pending
    }

    public mutating func record(_ presence: Presence, now: Date) {
        lastAction = (presence, now)
    }
}
import Foundation

public struct SignalFilter {
    public private(set) var value: Double?
    private var lastUpdate: Date?
    private var variance = 10.0
    private var velocity = 0.0

    public init() {}

    public mutating func reset() {
        value = nil
        lastUpdate = nil
        variance = 10
        velocity = 0
    }

    public mutating func update(_ raw: Double, noise: Double, now: Date) -> Double {
        if let lastUpdate, now.timeIntervalSince(lastUpdate) > 10 { reset() }
        let dt = max(0.1, min(10, now.timeIntervalSince(lastUpdate ?? now)))
        let prediction = (value ?? raw) + velocity * dt
        variance += dt * 2
        let gain = variance / (variance + noise)
        let next = prediction + gain * (raw - prediction)
        velocity = velocity * 0.8 + ((next - (value ?? next)) / dt) * 0.2
        variance *= 1 - gain
        value = next
        lastUpdate = now
        return next
    }
}
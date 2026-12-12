import XCTest
@testable import ProximityCore

final class PresenceEngineTests: XCTestCase {
    func testBaselineAndDelayedTransition() {
        var engine = PresenceEngine()
        let start = Date(timeIntervalSince1970: 0)
        func update(_ signal: Double, _ seconds: Double) -> Presence? {
            engine.update(signal: signal, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 15, now: start.addingTimeInterval(seconds))
        }
        XCTAssertNil(update(-50, 0))
        XCTAssertEqual(engine.presence, .present)
        XCTAssertNil(update(-70, 1))
        XCTAssertNil(update(-70, 15))
        XCTAssertEqual(update(-70, 16), .away)
        XCTAssertNil(update(-70, 30))
    }

    func testRecoveryCancelsPendingTransition() {
        var engine = PresenceEngine()
        let start = Date(timeIntervalSince1970: 0)
        _ = engine.update(signal: -50, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start)
        _ = engine.update(signal: -70, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(1))
        _ = engine.update(signal: -60, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(4))
        XCTAssertNil(engine.update(signal: -70, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(7)))
        XCTAssertEqual(engine.presence, .present)
    }

    func testStaleSignalCancelsPendingTransition() {
        var engine = PresenceEngine()
        let start = Date(timeIntervalSince1970: 0)
        _ = engine.update(signal: -50, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start)
        _ = engine.update(signal: -70, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(1))
        engine.cancelPending()
        XCTAssertNil(engine.update(signal: -70, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(20)))
        XCTAssertEqual(engine.update(signal: -70, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 5, now: start.addingTimeInterval(25)), .away)
    }

    func testInterruptionKeepsPresenceButRestartsDelay() {
        var engine = PresenceEngine()
        let start = Date(timeIntervalSince1970: 0)
        func update(_ signal: Double, _ seconds: Double) -> Presence? {
            engine.update(signal: signal, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 10, now: start.addingTimeInterval(seconds))
        }
        XCTAssertNil(update(-50, 0))
        XCTAssertNil(update(-70, 1))
        engine.cancelPending()
        XCTAssertEqual(engine.presence, .present)
        XCTAssertNil(update(-70, 30))
        XCTAssertNil(update(-70, 39))
        XCTAssertEqual(update(-70, 40), .away)
    }

    func testReturnAfterSignalLoss() {
        var engine = PresenceEngine()
        var filter = SignalFilter()
        let start = Date(timeIntervalSince1970: 0)
        func update(_ signal: Double, _ seconds: Double) -> Presence? {
            engine.update(signal: signal, threshold: -65, awayOffset: 3, returnOffset: 3, delay: 15, now: start.addingTimeInterval(seconds))
        }

        XCTAssertNil(update(filter.update(-50, noise: 10, now: start), 0))
        _ = filter.update(-90, noise: 10, now: start.addingTimeInterval(1))
        XCTAssertNil(update(-110, 61))
        XCTAssertEqual(update(-110, 76), .away)
        XCTAssertNil(update(filter.update(-50, noise: 10, now: start.addingTimeInterval(77)), 77))
        XCTAssertEqual(update(filter.update(-50, noise: 10, now: start.addingTimeInterval(92)), 92), .present)
    }
}
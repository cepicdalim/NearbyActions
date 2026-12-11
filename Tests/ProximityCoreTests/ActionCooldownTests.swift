import XCTest
@testable import ProximityCore

final class ActionCooldownTests: XCTestCase {
    func testReturnWaitsForCooldown() {
        var cooldown = ActionCooldown()
        let start = Date(timeIntervalSince1970: 0)
        cooldown.record(.away, now: start)
        XCTAssertFalse(cooldown.request(.present, now: start.addingTimeInterval(5), cooldown: 15))
        XCTAssertNil(cooldown.ready(currentPresence: .present, now: start.addingTimeInterval(14), cooldown: 15))
        XCTAssertEqual(cooldown.ready(currentPresence: .present, now: start.addingTimeInterval(15), cooldown: 15), .present)
        XCTAssertNil(cooldown.ready(currentPresence: .present, now: start.addingTimeInterval(16), cooldown: 15))
    }

    func testPendingActionIsCancelledWhenPresenceChanges() {
        var cooldown = ActionCooldown()
        let start = Date(timeIntervalSince1970: 0)
        cooldown.record(.away, now: start)
        XCTAssertFalse(cooldown.request(.present, now: start.addingTimeInterval(5), cooldown: 15))
        XCTAssertNil(cooldown.ready(currentPresence: .away, now: start.addingTimeInterval(15), cooldown: 15))
        XCTAssertNil(cooldown.pending)
    }
}
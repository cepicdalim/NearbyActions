import XCTest
@testable import ProximityCore

final class SignalFilterTests: XCTestCase {
    func testFreshSignalReplacesStaleTrend() {
        var filter = SignalFilter()
        let start = Date(timeIntervalSince1970: 0)
        _ = filter.update(-50, noise: 10, now: start)
        _ = filter.update(-90, noise: 10, now: start.addingTimeInterval(1))

        XCTAssertEqual(filter.update(-50, noise: 10, now: start.addingTimeInterval(62)), -50)
    }
}
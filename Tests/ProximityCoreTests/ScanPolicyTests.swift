import XCTest
@testable import ProximityCore

final class ScanPolicyTests: XCTestCase {
    func testScanningFollowsVisibilitySelectionAndAvailability() {
        XCTAssertFalse(ScanPolicy.shouldScan(isPoweredOn: true, isSleeping: false, isVisible: false, hasSelection: false))
        XCTAssertTrue(ScanPolicy.shouldScan(isPoweredOn: true, isSleeping: false, isVisible: true, hasSelection: false))
        XCTAssertTrue(ScanPolicy.shouldScan(isPoweredOn: true, isSleeping: false, isVisible: false, hasSelection: true))
        XCTAssertFalse(ScanPolicy.shouldScan(isPoweredOn: false, isSleeping: false, isVisible: true, hasSelection: true))
        XCTAssertFalse(ScanPolicy.shouldScan(isPoweredOn: true, isSleeping: true, isVisible: true, hasSelection: true))
    }

    func testBackgroundProcessesOnlySelectedDevice() {
        XCTAssertFalse(ScanPolicy.shouldProcess(isVisible: false, isSelected: false))
        XCTAssertTrue(ScanPolicy.shouldProcess(isVisible: false, isSelected: true))
        XCTAssertTrue(ScanPolicy.shouldProcess(isVisible: true, isSelected: false))
    }

    func testDuplicateFilteringKeepsRepeatedReadingsForMonitoring() {
        XCTAssertFalse(ScanPolicy.allowDuplicates(hasSelection: false))
        XCTAssertTrue(ScanPolicy.allowDuplicates(hasSelection: true))
    }
}
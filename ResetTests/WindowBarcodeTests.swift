import XCTest
@testable import Reset

/// The barcode is laid out as plain shapes (a Canvas put the menu on the GPU), so its layout is checked here.
final class WindowBarcodeTests: XCTestCase {
    func testOneDayRowLaysOutWindowsLimitAndNow() {
        let day = Calendar.current.startOfDay(for: Date())
        let now = day.addingTimeInterval(18 * 3600)
        let wins = [
            UsageWindow(start: day.addingTimeInterval(6 * 3600), end: day.addingTimeInterval(11 * 3600), autoStart: false, hitLimit: true),
            UsageWindow(start: day.addingTimeInterval(12 * 3600), end: day.addingTimeInterval(17 * 3600), autoStart: true, hitLimit: false),
        ]
        let m = WindowBarcode.marks(wins, days: 1, rowHeight: 14, labelW: 0, hoursH: 0, size: CGSize(width: 240, height: 14), now: now)
        XCTAssertEqual(m.map(\.kind), [.track, .filled, .limit, .outlined, .now])
        // 6:00 is a quarter of the way along a 240-point row; each window is inset by a point.
        XCTAssertEqual(m[1].rect.minX, 61, accuracy: 0.001)
        XCTAssertEqual(m[1].rect.width, 48, accuracy: 0.001)
        // The red tip sits at the end of the window that hit the limit.
        XCTAssertEqual(m[2].rect.maxX, m[1].rect.maxX, accuracy: 0.001)
        // Now is 18:00, three quarters along.
        XCTAssertEqual(m[4].rect.minX, 180, accuracy: 0.001)
    }

    func testAWindowCrossingMidnightIsCutAtTheDay() {
        let today = Calendar.current.startOfDay(for: Date())
        let w = UsageWindow(start: today.addingTimeInterval(-2 * 3600), end: today.addingTimeInterval(3 * 3600), autoStart: false, hitLimit: true)
        let m = WindowBarcode.marks([w], days: 2, rowHeight: 10, labelW: 0, hoursH: 0, size: CGSize(width: 240, height: 24),
                                    now: today.addingTimeInterval(4 * 3600))
        let filled = m.filter { $0.kind == .filled }
        XCTAssertEqual(filled.count, 2)
        // Only today's half ends the window, so only it gets the limit tip.
        XCTAssertEqual(m.filter { $0.kind == .limit }.count, 1)
        XCTAssertEqual(filled[1].rect.minY, 15, accuracy: 0.001) // second row: 10 high plus a 4-point gap, inset 1
    }
}

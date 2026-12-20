import XCTest
@testable import JapanTransit

final class LastTrainReminderTests: XCTestCase {
    private func tokyo(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        LastTrainReminder.calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    /// 폰이 어느 시간대에 있든 일본 밤 10시 30분, 지났으면 다음 날.
    func testFiresAtHalfPastTenInJapan() {
        XCTAssertEqual(LastTrainReminder.fireDate(after: tokyo(5, 14, 0)), tokyo(5, 22, 30))
        XCTAssertEqual(LastTrainReminder.fireDate(after: tokyo(5, 22, 45)), tokyo(6, 22, 30))
    }

    /// 알림은 막차 안내가 뜨는 때보다 앞선다.
    func testFiresBeforeLastTrainNotice() {
        XCTAssertFalse(LastTrain.isNear(LastTrainReminder.fireDate(after: tokyo(5, 14, 0))!))
    }
}

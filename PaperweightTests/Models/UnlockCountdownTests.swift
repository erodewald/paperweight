import XCTest

#if os(iOS)
final class UnlockCountdownTests: XCTestCase {

    private let en = TestLocale.en
    private let cal = TestLocale.calendar

    override func setUp() { TestLocale.useTestBundle() }

    /// Sunday 2026-01-04 at a given time; day index 0.
    private func sunday(_ hour: Int, _ minute: Int) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 1; c.day = 4; c.hour = hour; c.minute = minute
        return Calendar.current.date(from: c)!
    }

    private func resolver(_ schedule: PaperweightSchedule? = nil,
                          exceptions: [DayException] = []) -> ScheduleResolver {
        ScheduleResolver(schedule: schedule, exceptions: exceptions, calendar: cal)
    }

    // MARK: Timeline

    func test_runsFromTheTapToTheExpiryAndNoFurther() throws {
        let c = try XCTUnwrap(UnlockCountdown(startedAt: sunday(14, 0), expiresAt: sunday(14, 15), resolver: resolver()))
        XCTAssertEqual(c.interval, sunday(14, 0)...sunday(14, 15))
        XCTAssertEqual(c.quietAt, sunday(14, 15))
    }

    func test_nothingToShowOnceTheUnlockIsOver() {
        XCTAssertNil(UnlockCountdown(startedAt: sunday(14, 15), expiresAt: sunday(14, 15), resolver: resolver()))
        XCTAssertNil(UnlockCountdown(startedAt: sunday(14, 16), expiresAt: sunday(14, 15), resolver: resolver()))
    }

    /// Open hours start at 14:00 and the unlock closes at 14:10: the phone does
    /// not go quiet then, so the line must not say it does.
    func test_unlockRunningIntoOpenHours_namesTheEndOfTheOpenHours() throws {
        var s = PaperweightSchedule()
        for hour in 14..<17 { s.setFree(day: 0, hour: hour, true) }
        let c = try XCTUnwrap(UnlockCountdown(startedAt: sunday(13, 55), expiresAt: sunday(14, 10), resolver: resolver(s)))
        XCTAssertEqual(c.interval.upperBound, sunday(14, 10), "the countdown still ends with the unlock")
        XCTAssertEqual(c.quietAt, sunday(17, 0))
    }

    func test_noCountdownWhenNoQuietIsAhead() {
        var s = PaperweightSchedule()
        for day in 0..<7 { for hour in 0..<24 { s.setFree(day: day, hour: hour, true) } }
        XCTAssertNil(UnlockCountdown(startedAt: sunday(14, 0), expiresAt: sunday(14, 15), resolver: resolver(s)))
    }

    /// The system hands the widget extension an encoded copy.
    func test_survivesEncoding() throws {
        let c = try XCTUnwrap(UnlockCountdown(startedAt: sunday(14, 0), expiresAt: sunday(14, 15), resolver: resolver()))
        XCTAssertEqual(try JSONDecoder().decode(UnlockCountdown.self, from: JSONEncoder().encode(c)), c)
    }

    // MARK: Copy

    func test_copySaysOpenAndWhenQuietReturns() throws {
        let c = try XCTUnwrap(UnlockCountdown(startedAt: sunday(14, 0), expiresAt: sunday(14, 15), resolver: resolver()))
        XCTAssertEqual(c.eyebrow(locale: en), "OPEN")
        let time = WidgetState.clock(sunday(14, 15), calendar: cal, locale: en)
        XCTAssertEqual(c.quietLine(calendar: cal, locale: en), "quiet at \(time)")
    }

    func test_copyNamesTomorrowAcrossMidnight() throws {
        let end = sunday(23, 55).addingTimeInterval(15 * 60)
        let c = try XCTUnwrap(UnlockCountdown(startedAt: sunday(23, 55), expiresAt: end, resolver: resolver()))
        let time = WidgetState.clock(end, calendar: cal, locale: en)
        XCTAssertEqual(c.quietLine(calendar: cal, locale: en), "quiet at \(time) tmrw")
    }
}
#endif

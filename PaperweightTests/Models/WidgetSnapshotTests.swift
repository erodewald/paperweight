import XCTest

#if os(iOS)
final class WidgetSnapshotTests: XCTestCase {

    private let en = TestLocale.en
    private let cal = TestLocale.calendar

    override func setUp() { TestLocale.useTestBundle() }

    /// Sunday 2026-01-04, 14:00 local — day index 0, half-hour 28.
    private var reference: Date {
        var c = DateComponents()
        c.year = 2026; c.month = 1; c.day = 4; c.hour = 14; c.minute = 0
        return Calendar.current.date(from: c)!
    }

    /// A snapshot that has cleared every setup gate, so `state(at:)` reaches the
    /// running states.
    private func readySnapshot(schedule: PaperweightSchedule? = nil) -> WidgetSnapshot {
        var s = WidgetSnapshot()
        s.isArmed = true
        s.hasSelection = true
        s.hasNFCToken = true
        s.isScreenTimeAuthorized = true
        s.schedule = schedule
        return s
    }

    // MARK: Precedence

    func test_unauthorized_outranksEverything() {
        var s = readySnapshot()
        s.isScreenTimeAuthorized = false
        s.unlockExpiresAt = reference.addingTimeInterval(600)
        XCTAssertEqual(s.state(at: reference), .notAuthorized)
    }

    func test_nothingChosen_outranksArmedState() {
        var s = readySnapshot()
        s.hasSelection = false
        XCTAssertEqual(s.state(at: reference), .nothingChosen)
    }

    func test_noUnlockMethod_showsNoWayBack_evenWhenDisarmed() {
        var s = readySnapshot()
        s.isArmed = false
        s.hasNFCToken = false
        s.hasRecoveryCodes = false
        XCTAssertEqual(s.state(at: reference), .noWayBack)
    }

    func test_recoveryCodesAloneSatisfyUnlockMethod() {
        var s = readySnapshot()
        s.hasNFCToken = false
        s.hasRecoveryCodes = true
        XCTAssertEqual(s.state(at: reference), .quietOpen)
    }

    func test_disarmed_showsOff() {
        var s = readySnapshot()
        s.isArmed = false
        XCTAssertEqual(s.state(at: reference), .off)
    }

    /// The unlock resolves in minutes and the cool-off in a day; the sooner one
    /// is the more useful fact.
    func test_timedUnlock_outranksCoolOff() {
        var s = readySnapshot()
        s.unlockExpiresAt = reference.addingTimeInterval(600)
        s.coolOffReleaseDate = reference.addingTimeInterval(86_400)
        guard case .timedUnlock = s.state(at: reference) else {
            return XCTFail("expected timedUnlock, got \(s.state(at: reference))")
        }
    }

    func test_expiredUnlock_fallsThroughToCoolOff() {
        var s = readySnapshot()
        s.unlockExpiresAt = reference.addingTimeInterval(-1)
        s.coolOffReleaseDate = reference.addingTimeInterval(86_400)
        guard case .coolOff = s.state(at: reference) else {
            return XCTFail("expected coolOff, got \(s.state(at: reference))")
        }
    }

    func test_unlockRing_depletesAcrossTheWindow() {
        var s = readySnapshot()
        s.unlockDuration = 900
        s.unlockExpiresAt = reference.addingTimeInterval(450)
        guard case .timedUnlock(_, let fraction) = s.state(at: reference) else {
            return XCTFail("expected timedUnlock")
        }
        XCTAssertEqual(fraction, 0.5, accuracy: 0.001)
    }

    // MARK: Schedule-driven states

    func test_noSchedule_isQuietOpen() {
        XCTAssertEqual(readySnapshot().state(at: reference), .quietOpen)
    }

    func test_emptySchedule_isQuietOpen() {
        XCTAssertEqual(readySnapshot(schedule: PaperweightSchedule()).state(at: reference), .quietOpen)
    }

    func test_insideFreeWindow_isFreeWindow() {
        var schedule = PaperweightSchedule()
        for hour in 13..<16 { schedule.setFree(day: 0, hour: hour, true) }
        guard case .freeWindow(let ends, _) = readySnapshot(schedule: schedule).state(at: reference) else {
            return XCTFail("expected freeWindow")
        }
        XCTAssertEqual(ends.timeIntervalSince(reference), 2 * 3600, accuracy: 1)
    }

    func test_outsideFreeWindow_isQuietBounded() {
        var schedule = PaperweightSchedule()
        for hour in 17..<21 { schedule.setFree(day: 0, hour: hour, true) }
        guard case .quietBounded(let ends, _) = readySnapshot(schedule: schedule).state(at: reference) else {
            return XCTFail("expected quietBounded")
        }
        XCTAssertEqual(ends.timeIntervalSince(reference), 3 * 3600, accuracy: 1)
    }

    /// An all-free schedule leaves nothing quiet, so the widget shouldn't claim a
    /// countdown it can't produce.
    func test_alwaysFreeSchedule_readsAsOff() {
        XCTAssertEqual(readySnapshot(schedule: .alwaysFree()).state(at: reference), .off)
    }

    func test_coolOffRing_depletesAcrossTheDelay() {
        var s = readySnapshot()
        s.coolOffRequestedAt = reference.addingTimeInterval(-86_400)
        s.coolOffReleaseDate = reference.addingTimeInterval(86_400)
        guard case .coolOff(_, let fraction) = s.state(at: reference) else {
            return XCTFail("expected coolOff")
        }
        XCTAssertEqual(fraction, 0.5, accuracy: 0.001)
    }

    /// A cool-off written by a build that didn't record the request date still
    /// renders — it just draws an empty track instead of a wrong arc.
    func test_coolOffWithoutRequestDate_hasNoArc() {
        var s = readySnapshot()
        s.coolOffReleaseDate = reference.addingTimeInterval(86_400)
        XCTAssertEqual(s.state(at: reference).ringProgress, 0)
    }

    // MARK: Boundaries

    func test_nextBoundary_isTheSoonestOfAll() {
        var schedule = PaperweightSchedule()
        for hour in 17..<21 { schedule.setFree(day: 0, hour: hour, true) }
        var s = readySnapshot(schedule: schedule)
        s.unlockExpiresAt = reference.addingTimeInterval(600)

        XCTAssertEqual(s.nextBoundary(at: reference)?.timeIntervalSince(reference) ?? 0,
                       600, accuracy: 1)
    }

    func test_nextBoundary_nilWhenNothingScheduled() {
        XCTAssertNil(readySnapshot().nextBoundary(at: reference))
    }

    /// Sunday 14:00 inside a quiet-all-day exception over a schedule that has a
    /// Sunday 13–17 open window: quiet, and the boundary is Monday's first open slot.
    func test_stateAndBoundaryAcrossAnExceptionEdge() throws {
        var schedule = PaperweightSchedule()
        for hour in 13..<17 { schedule.setFree(day: 0, hour: hour, true) }
        for hour in 9..<12 { schedule.setFree(day: 1, hour: hour, true) }
        var s = readySnapshot(schedule: schedule)
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        s.dayExceptions = [DayException(firstDay: sunday, lastDay: sunday, treatment: .quietAllDay)]

        let monday9 = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 9))!
        guard case .quietBounded(let ends, _) = s.state(at: reference) else { return XCTFail("expected quietBounded") }
        XCTAssertEqual(ends, monday9)
        XCTAssertEqual(s.nextBoundary(at: reference), monday9)
    }

    func test_dayOffOverAnEmptyScheduleIsOff() {
        var s = readySnapshot(schedule: PaperweightSchedule())
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        s.dayExceptions = [DayException(firstDay: sunday, lastDay: sunday, treatment: .openAllDay)]
        // Open, and the next quiet slot is Monday 00:00 — a bounded open window.
        guard case .freeWindow(let ends, _) = s.state(at: reference) else { return XCTFail("expected freeWindow") }
        XCTAssertEqual(ends, Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 5))!)
    }

    // MARK: Planned day

    /// Sunday quiet by exception: the widget names the day and a tap opens it.
    func test_plannedDay_isTheExceptionDecidingTheSchedule() {
        var s = readySnapshot(schedule: .weekdayEvenings())
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        let demo = DayException(firstDay: sunday, lastDay: sunday, treatment: .quietAllDay, note: "Demo day")
        s.dayExceptions = [demo]

        XCTAssertEqual(s.plannedDay(at: reference)?.id, demo.id)
        let state = s.state(at: reference)
        XCTAssertEqual(state.url(plannedDay: demo), demo.deepLink)
        XCTAssertEqual(state.copy(at: reference, plannedDay: demo, calendar: cal, locale: en).planned,
                       "Planned · Demo day")
    }

    func test_plannedDay_nilOnAnOrdinaryDay() {
        let s = readySnapshot(schedule: .weekdayEvenings())
        XCTAssertNil(s.plannedDay(at: reference))
        XCTAssertNil(s.state(at: reference).copy(at: reference, calendar: cal, locale: en).planned)
        XCTAssertEqual(s.state(at: reference).url(plannedDay: nil), URL(string: "paperweight://home"))
    }

    /// A day off is planned too: an open-all-day exception reads as a free
    /// window, and the widget still says why.
    func test_plannedDay_coversADayOff() {
        var s = readySnapshot(schedule: .weekdayEvenings())
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        s.dayExceptions = [DayException(firstDay: sunday, lastDay: sunday, treatment: .openAllDay)]
        guard case .freeWindow = s.state(at: reference) else { return XCTFail("expected freeWindow") }
        XCTAssertNotNil(s.plannedDay(at: reference))
    }

    /// A day off longer than the resolver looks ahead has no boundary to count
    /// to, so the state is `.off`. It is still the planned day that opened it.
    func test_plannedDay_coversADayOffWithNoBoundaryInReach() {
        var s = readySnapshot(schedule: .weekdayEvenings())
        let long = DayException(firstDay: DayKey(year: 2026, month: 1, day: 4),
                                lastDay: DayKey(year: 2026, month: 4, day: 4), treatment: .openAllDay)
        s.dayExceptions = [long]
        XCTAssertEqual(s.state(at: reference), .off)
        XCTAssertEqual(s.plannedDay(at: reference)?.id, long.id)
    }

    func test_plannedDay_nilWhenDisarmed() {
        var s = readySnapshot(schedule: .weekdayEvenings())
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        s.dayExceptions = [DayException(firstDay: sunday, lastDay: sunday, treatment: .quietAllDay)]
        s.isArmed = false
        XCTAssertNil(s.plannedDay(at: reference))
    }

    /// A timed unlock is the reason the shield is down, not the planned day, so
    /// the unlock keeps its own copy and its own link.
    func test_plannedDay_yieldsToATimedUnlock() {
        var s = readySnapshot(schedule: .weekdayEvenings())
        let sunday = DayKey(year: 2026, month: 1, day: 4)
        s.dayExceptions = [DayException(firstDay: sunday, lastDay: sunday, treatment: .quietAllDay)]
        s.unlockExpiresAt = reference.addingTimeInterval(600)
        XCTAssertNil(s.plannedDay(at: reference))
        XCTAssertEqual(s.state(at: reference).url(plannedDay: nil), URL(string: "paperweight://unlock"))
    }

    // MARK: Copy

    func test_copyNeverSaysBlocked() {
        let states: [WidgetState] = [
            .unwritten, .notAuthorized, .nothingChosen, .noWayBack, .off,
            .quietOpen,
            .quietBounded(ends: reference.addingTimeInterval(3600), fraction: 0.5),
            .freeWindow(ends: reference.addingTimeInterval(3600), fraction: 0.5),
            .timedUnlock(ends: reference.addingTimeInterval(600), fraction: 0.5),
            .coolOff(ends: reference.addingTimeInterval(86_400), fraction: 0.5),
        ]

        let sunday = DayKey(year: 2026, month: 1, day: 4)
        let planned = DayException(firstDay: sunday, lastDay: sunday, treatment: .quietAllDay)
        for state in states {
            let copy = state.copy(at: reference, plannedDay: planned, calendar: cal, locale: en)
            for line in [copy.eyebrow, copy.caption, copy.accessoryValue,
                         copy.accessoryLine, copy.boundaryLine, copy.planned ?? ""] {
                XCTAssertFalse(line.lowercased().contains("block"),
                               "\(state) says \"block\" in: \(line)")
                XCTAssertFalse(line.lowercased().contains("restrict"),
                               "\(state) says \"restrict\" in: \(line)")
                XCTAssertFalse(line.contains("!"), "\(state) has an exclamation mark: \(line)")
            }
        }
    }

    /// The Lock Screen renders accessories in vibrant mode, where colour flattens
    /// to luminance — so no two states may rely on tint alone to be told apart.
    func test_everyDormantStateHasADistinctGlyph() {
        let dormant: [WidgetState] = [.notAuthorized, .nothingChosen, .noWayBack, .off]
        let glyphs = dormant.compactMap(\.glyph)
        XCTAssertEqual(glyphs.count, dormant.count, "a dormant state is missing its glyph")
        XCTAssertEqual(Set(glyphs).count, glyphs.count, "two dormant states share a glyph")
    }

    func test_rectangularLinesFitTheLockScreen() {
        let states: [WidgetState] = [
            .unwritten, .notAuthorized, .nothingChosen, .noWayBack, .off, .quietOpen,
            .quietBounded(ends: reference.addingTimeInterval(12 * 3600), fraction: 0.5),
            .freeWindow(ends: reference.addingTimeInterval(3600), fraction: 0.5),
            .timedUnlock(ends: reference.addingTimeInterval(600), fraction: 0.5),
            // Day-qualified boundaries are the long ones — "tomorrow" is the
            // worst case, longer than any abbreviated weekday.
            .quietBounded(ends: reference.addingTimeInterval(26 * 3600), fraction: 0.5),
            .freeWindow(ends: reference.addingTimeInterval(51 * 3600), fraction: 0.5),
        ]
        for state in states {
            let copy = state.copy(at: reference, calendar: cal, locale: en)
            XCTAssertLessThanOrEqual(copy.accessoryValue.count, 24, "\(state): \(copy.accessoryValue)")
            XCTAssertLessThanOrEqual(copy.accessoryLine.count, 24, "\(state): \(copy.accessoryLine)")
        }
    }

    func test_compactDuration() {
        XCTAssertEqual(WidgetState.compactDuration(3 * 3600 + 20 * 60, locale: en), "3h 20m")
        XCTAssertEqual(WidgetState.compactDuration(3 * 3600, locale: en), "3h")
        XCTAssertEqual(WidgetState.compactDuration(42 * 60, locale: en), "42m")
        // A boundary that has arrived is a different state, never "0m".
        XCTAssertEqual(WidgetState.compactDuration(0, locale: en), "1m")
        XCTAssertEqual(WidgetState.compactDuration(-500, locale: en), "1m")
    }

    /// Past a day, nobody thinks in hours: "63h 44m" becomes "2½ days". Rounded
    /// to the nearest half day, because the boundary line beside it carries the
    /// exact time.
    func test_compactDuration_speaksInDaysPastTwentyFourHours() {
        XCTAssertEqual(WidgetState.compactDuration(23 * 3600 + 59 * 60, locale: en), "23h 59m")
        XCTAssertEqual(WidgetState.compactDuration(24 * 3600, locale: en), "1 day")
        XCTAssertEqual(WidgetState.compactDuration(29 * 3600, locale: en), "1 day")
        XCTAssertEqual(WidgetState.compactDuration(36 * 3600, locale: en), "1½ days")
        XCTAssertEqual(WidgetState.compactDuration(63 * 3600 + 44 * 60, locale: en), "2½ days")
        XCTAssertEqual(WidgetState.compactDuration(70 * 3600, locale: en), "3 days")
        XCTAssertEqual(WidgetState.compactDuration(7 * 24 * 3600, locale: en), "7 days")
    }

    /// "1 day" and "2 days" are a catalog plural rule, so other languages can
    /// have their own. Fails if the variation is missing from the catalog.
    func test_dayDurations_usePluralRules() {
        XCTAssertEqual(WidgetState.compactDuration(24 * 3600, locale: en), "1 day")
        XCTAssertEqual(WidgetState.compactDuration(48 * 3600, locale: en), "2 days")
        XCTAssertEqual(WidgetState.compactDuration(36 * 3600, locale: en), "1½ days")
    }

    // MARK: Boundaries that aren't today

    /// A bare "02:00" reads as *tonight*. That's fine when it is tonight, and
    /// badly wrong when the free window runs 51 hours to Tuesday — the widget
    /// was telling people to expect quiet in a few hours.
    func test_boundaryLaterTodayStaysBareTime() {
        let ends = reference.addingTimeInterval(3 * 3600) // Sunday 17:00
        let copy = WidgetState.freeWindow(ends: ends, fraction: 0.5).copy(at: reference, calendar: cal, locale: en)
        XCTAssertEqual(copy.boundaryLine, "Open until \(WidgetState.clock(ends, calendar: cal, locale: en)), then quiet")
    }

    func test_boundaryTomorrowSaysTomorrow() {
        let ends = reference.addingTimeInterval(24 * 3600) // Monday 14:00
        let copy = WidgetState.freeWindow(ends: ends, fraction: 0.5).copy(at: reference, calendar: cal, locale: en)
        XCTAssertTrue(copy.boundaryLine.contains("tomorrow"), copy.boundaryLine)
    }

    func test_boundaryDaysOutNamesTheWeekday() {
        let ends = reference.addingTimeInterval(51 * 3600) // Tuesday 17:00
        let copy = WidgetState.freeWindow(ends: ends, fraction: 0.5).copy(at: reference, calendar: cal, locale: en)
        XCTAssertTrue(copy.boundaryLine.contains("Tuesday"), copy.boundaryLine)
        XCTAssertFalse(copy.boundaryLine.contains("tomorrow"), copy.boundaryLine)
    }

    /// Day-based, not 24-hour-based: 40 minutes across midnight is still a
    /// different day, and "00:10" alone would read as ten past midnight tonight.
    func test_boundaryJustPastMidnightSaysTomorrow() {
        let lateSunday = reference.addingTimeInterval(9.5 * 3600) // 23:30
        let ends = lateSunday.addingTimeInterval(40 * 60)         // Monday 00:10
        let copy = WidgetState.quietBounded(ends: ends, fraction: 0.5).copy(at: lateSunday, calendar: cal, locale: en)
        XCTAssertTrue(copy.boundaryLine.contains("tomorrow"), copy.boundaryLine)
    }

    // MARK: Deep links

    func test_setupStatesLinkToTheirFix() {
        XCTAssertEqual(WidgetState.nothingChosen.url?.host, "choose-apps")
        XCTAssertEqual(WidgetState.noWayBack.url?.host, "unlock-setup")
        XCTAssertEqual(WidgetState.timedUnlock(ends: reference, fraction: 1).url?.host, "unlock")
        XCTAssertEqual(WidgetState.quietOpen.url?.host, "home")
    }

    // MARK: Round-tripping

    func test_snapshotSurvivesEncodeDecode() throws {
        var s = readySnapshot(schedule: .weekdayEvenings())
        s.coolOffReleaseDate = reference
        s.unlockExpiresAt = reference.addingTimeInterval(600)
        s.unlockDuration = 1200

        let decoded = try JSONDecoder().decode(
            WidgetSnapshot.self, from: try JSONEncoder().encode(s))

        XCTAssertEqual(decoded, s)
    }

    /// Forward compatibility: a snapshot written by a build that didn't know
    /// about these keys still decodes with defaults, same as PaperweightConfig.
    func test_partialSnapshotDecodesWithDefaults() throws {
        let json = Data(#"{"isArmed":true}"#.utf8)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: json)

        XCTAssertTrue(decoded.isArmed)
        XCTAssertFalse(decoded.hasSelection)
        XCTAssertNil(decoded.schedule)
        XCTAssertEqual(decoded.unlockDuration, Paperweight.defaultUnlockDuration)
    }

    func test_decodingASnapshotWithoutDayExceptionsGivesAnEmptyList() throws {
        let data = Data(#"{"isArmed":true}"#.utf8)
        let s = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(s.dayExceptions, [])
    }

    func test_snapshotFromConfigCopiesDayExceptions() {
        var config = PaperweightConfig()
        config.dayExceptions = [DayException(firstDay: DayKey(year: 2026, month: 9, day: 18),
                                             lastDay: DayKey(year: 2026, month: 9, day: 18),
                                             treatment: .quietAllDay)]
        let s = WidgetSnapshot(config: config, isScreenTimeAuthorized: true)
        XCTAssertEqual(s.dayExceptions, config.dayExceptions)
    }
}
#endif

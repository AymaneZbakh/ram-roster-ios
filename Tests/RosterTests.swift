import EventKit
import SwiftUI
import WidgetKit
import XCTest
@testable import RAMRoster

private func date(_ text: String) -> Date { portalDate(text + ":00Z")! }
private let utc = Times(utc: true), home = Times(zone: .casablanca), paris = Times(zone: TimeZone(identifier: "Europe/Paris")!)
private let evening = date("2026-12-14T17:00")
private let december = Month(Day(year: 2026, month: 12, day: 14))
private func dec(_ day: Int) -> Day { Day(year: 2026, month: 12, day: day) }

private func file(_ name: String) throws -> Data {
    try Data(contentsOf: XCTUnwrap(Bundle(for: RosterTests.self).url(forResource: name, withExtension: "json")))
}
private func roster(_ name: String = "roster") throws -> Roster { try Roster(portal: file(name)) }
private func made(_ activities: String, crew: String = "4242") throws -> Roster { try Roster(portal: Data(#"{"entity":{"crewId":\#(crew),"activities":[\#(activities)]}}"#.utf8)) }
private func flight(_ start: String, _ end: String, more: String = "") -> String {
    #"{"type":"trip","activities":[{"type":"flight-leg","carrier":"AT","flightNumber":760,"startStation":"CMN","endStation":"CDG","dor":"15DEC2026","startTime":"\#(start):00Z","endTime":"\#(end):00Z","blockTimeMinutes":185\#(more)}]}"#
}

final class RosterTests: XCTestCase {
    func testReadsEveryKindOfDuty() throws {
        let roster = try roster()
        XCTAssertEqual(roster.crewId, "4242")
        XCTAssertEqual(roster.duties.map(\.title), ["CMN → CDG → CMN", "CMN → BRU → CMN", "Reserve 3", "CMN → ALG → CMN", "Day off", "CMN → CDG → CMN", "Reserve 3", "CMN → BRU → CMN", "CMN → LIS → CMN", "Simulator", "CMN → DSS → CMN", "Leave", "Leave", "Leave"])
        let trip = roster.duties[5]
        XCTAssertEqual(trip.steps.map(\.kind), [.report, .flight, .layover, .report, .flight])
        XCTAssertEqual(trip.report, date("2026-12-15T07:00"))
        XCTAssertEqual(trip.destination, "CDG")
        XCTAssertEqual(trip.steps[1].crew.map(\.name), ["Youssef Alami", "Nadia Bennis", "Karim Tazi", "Lina Fassi", "Sami Testeur"])
        XCTAssertEqual([trip.steps[2].hotel, roster.duties[0].steps[2].hotel], ["Hotel Test CR7 - COCKPIT CREW BOOKING", "Crew Hotel Paris"])
        XCTAssertEqual(roster.duties[9].crew.map { "\($0.name), \($0.role)" }, ["Reda Lahlou, Examiner", "Youssef Alami, CDB", "Sami Testeur, FO"])
        XCTAssertEqual(roster.duties[6].crew.map(\.name), ["Omar Idrissi", "Hicham Sefrioui", "Sara Kettani", "Sami Testeur"])
        XCTAssertEqual(roster.duties[2].crew, [])
        XCTAssertEqual(Set(roster.duties.map(\.id)).count, 14)
    }

    func testUnderstandsWhatTheRealPortalVaries() throws {
        // The crew number as text, a flight as a passenger, a cancelled one, codes of every family.
        let roster = try made([
            flight("2026-12-15T08:00", "2026-12-15T11:05", more: #","role":{"id":"DH","isPassive":true},"isCancelled":true,"statusLabel":"ETD: +0:21""#),
            #"{"type":"personal-activity","startTime":"2026-12-16T00:00:00Z","durationMinutes":1440,"activityCode":{"id":"CM","description":"REPOS"}}"#,
            #"{"type":"trip","activities":[{"type":"ground-task","startTime":"2026-12-17T08:00:00Z","endTime":"2026-12-17T12:00:00Z","activityCode":{"id":"CR2","group":"TRN","description":"GROUND SCHOOL"}}]}"#,
            #"{"type":"something-new","startTime":"2026-12-18T08:00:00Z","endTime":"2026-12-18T12:00:00Z","activityCode":{"id":"XYZ","description":""}}"#,
            #"{"type":"trip","activities":[]}"#, #"{"type":"personal-activity","startTime":"soon"}"#,
        ].joined(separator: ","), crew: #""4242""#)
        XCTAssertEqual(roster.crewId, "4242")
        XCTAssertEqual(roster.duties.map(\.title), ["CMN → CDG", "Medical rest", "Ground school", "XYZ"])
        XCTAssertEqual(roster.duties.map(\.kind), [.flight, .medical, .training, .other])
        let first = roster.flights[0]
        XCTAssertTrue(first.passenger && first.cancelled)
        XCTAssertEqual(first.status, "ETD: +0:21")
        XCTAssertTrue(roster.duties[1].allDay)
    }

    /// Nobody has seen yet where RAM puts the names of a reserve: any list inside the duty counts, and nobody appears twice.
    func testFindsThePeopleOfAReserveInAnyList() throws {
        let idrissi = #"{"crewId":7005,"givenNames":"OMAR","surname":"IDRISSI"#
        let reserve = try made(#"{"type":"trip","standbyGroup":{"members":[\#(idrissi)"},{"crewId":7008,"givenNames":"HICHAM","surname":"SEFRIOUI","position":{"id":"OPL"}}]},"activities":[{"type":"ground-task","isStandby":true,"startTime":"2026-12-19T00:00:00Z","endTime":"2026-12-19T06:00:00Z","activityCode":{"id":"RV7","description":"RESERVE 7"},"otherCrew":[\#(idrissi)","position":"CDB"}]}]}"#).duties[0]
        XCTAssertEqual(reserve.title, "Reserve 7")
        XCTAssertEqual(Set(reserve.crew.map { "\($0.name), \($0.role)" }), ["Omar Idrissi, CDB", "Hicham Sefrioui, FO"])
        XCTAssertEqual(reserve.crew.count, 2)
    }

    /// RAM says who instructs and who is trained. That a colleague asked for the flight is theirs to tell.
    func testReadsWhoInstructsAndWhoIsTrained() throws {
        let tags = #","trainingTags":[{"id":"I","descr":"Instructor","crewIds":["7001"]},{"id":"S","crewIds":[7004]},{"id":"T","crewIds":["7004"]},{"id":"CL","crewIds":["7006"]},{"id":"REQUEST_CBR","crewIds":["7003"]}]"#
        let step = try XCTUnwrap(made(flight("2026-12-15T08:00", "2026-12-15T11:05", more: tags)).flights.first)
        XCTAssertEqual(step.tags, ["7001": "Instructor", "7004": "Trainee", "7006": "Trainee"])
        XCTAssertNil(try made(flight("2026-12-15T08:00", "2026-12-15T11:05")).flights.first?.tags)
        // RAM writes a pilot in training as EP.
        let trainee = Mate(id: "7010", first: "Adam", last: "Berrada", position: "EP")
        XCTAssertEqual([trainee.role, String(trainee.isPilot)], ["FO", "true"])
    }

    /// After an update of the app, the roster saved by the version before still opens without a connection.
    func testOpensARosterSavedByAnOlderVersion() throws {
        let now = try roster()
        XCTAssertEqual(try JSONDecoder().decode(Roster.self, from: JSONEncoder().encode(now)), now)
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(now)) as? [String: Any])
        saved["duties"] = try XCTUnwrap(saved["duties"] as? [[String: Any]]).map { $0.filter { !["trip", "role", "details", "crew"].contains($0.key) } }
        let opened = try JSONDecoder().decode(Roster.self, from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertEqual(opened.duties.map(\.id), now.duties.map(\.id))
        XCTAssertEqual(opened.duties.map(\.steps), now.duties.map(\.steps))
        // The missing names are not a change of the roster.
        XCTAssertEqual(now.changes(since: opened, now: evening), [])
    }

    func testTheCardHasItsFont() {
        for name in ["Montserrat-ExtraBold", "Montserrat-Bold", "Montserrat-SemiBold", "Montserrat-Medium"] { XCTAssertNotNil(UIFont(name: name, size: 20), name) }
    }

    func testRefusesWhatIsNotARoster() {
        for text in ["", "<html>", #"{"error":"maintenance"}"#, #"{"entity":{}}"#, "[]"] { XCTAssertThrowsError(try Roster(portal: Data(text.utf8)), text) }
    }

    func testMonthDayByDay() throws {
        let rows = try roster().rows(december, utc, today: dec(14))
        XCTAssertEqual(rows.map { $0.days.count == 1 ? "\($0.days[0].day)" : "\($0.days[0].day)-\($0.days.last!.day)" },
                       ["1", "2", "3-5", "6", "7", "8", "9", "10", "11", "12-13", "14", "15", "16", "17-18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29-31"])
        func titles(_ day: Int) -> [String] { rows.first { $0.days.contains(dec(day)) }!.entries.map { "\($0.title) \($0.note) \($0.time) \($0.length)".trimmingCharacters(in: .whitespaces) } }
        XCTAssertEqual(titles(4), ["OFF"])
        XCTAssertEqual(titles(14), ["Day off"])
        XCTAssertEqual(titles(15), ["CMN → CDG AT 760 08:00 to 11:05 3:05", "Layover CDG 19:25"])
        XCTAssertEqual(titles(19), ["Reserve 3 RV3 06:00 to 14:00 8:00"])
        XCTAssertEqual(titles(24), ["Simulator FB 08:00 to 12:00 4:00"])
        XCTAssertEqual(titles(27), ["Layover DSS 21:40"])
        XCTAssertEqual(titles(30), ["Leave"])
        XCTAssertNil(rows.last!.entries[0].duty)
        // November and January hold nothing: the app must not call that free time.
        XCTAssertEqual(try roster().rows(december.adding(1), utc, today: dec(14)).map(\.entries).flatMap { $0.map(\.title) }, ["Nothing in the roster"])
    }

    func testLongLayoverAndLateLanding() throws {
        let trip = #"{"type":"trip","activities":[{"type":"flight-leg","flightNumber":1,"startStation":"CMN","endStation":"JFK","startTime":"2026-12-02T22:00:00Z","endTime":"2026-12-03T06:00:00Z"},{"type":"layover","startStation":"JFK","endStation":"JFK","startTime":"2026-12-03T06:30:00Z","endTime":"2026-12-05T20:00:00Z"},{"type":"flight-leg","flightNumber":2,"startStation":"JFK","endStation":"CMN","startTime":"2026-12-05T21:00:00Z","endTime":"2026-12-06T04:00:00Z"}]}"#
        let roster = try made(trip)
        XCTAssertEqual(roster.entries(on: dec(4), utc).map(\.entry.title), ["Layover JFK"])
        XCTAssertEqual(roster.entries(on: dec(6), utc).map(\.entry.time), ["Lands 04:00"])
        XCTAssertEqual(roster.totals(december, utc).free, 0)
        XCTAssertEqual(ribbons(roster), ["JFK 2-6"])
    }

    /// The ribbons of a month, with "<" and ">" where they come from another week or go on in the next one.
    private func ribbons(_ roster: Roster, _ month: Month = december) -> [String] {
        roster.ribbons(month, utc).map { "\($0.tag) \($0.starts ? "" : "<")\($0.first.day)-\($0.last.day)\($0.ends ? "" : ">")" }
    }

    /// A trip is one ribbon, cut only between Sunday and Monday. Days of leave in a row are one ribbon too, though the portal writes each on its own.
    func testRibbonsOfTheCalendar() throws {
        XCTAssertEqual(ribbons(try roster()), ["CDG 1-2", "BRU 6-6", "RV3 8-8", "ALG 10-11", "Off 14-14", "CDG 15-16", "RV3 19-19", "BRU 20-20", "LIS 22-23", "SIM 24-24", "DSS 26-27>", "DSS <28-28", "Leave 29-31"])
        // Over the end of a month: it goes on in the next one, where it does not start again.
        let trip = try made(flight("2026-12-31T22:00", "2027-01-01T01:05"))
        XCTAssertEqual(ribbons(trip), ["CDG 31-31>"])
        XCTAssertEqual(ribbons(trip, Month(Day(year: 2027, month: 1, day: 1))), ["CDG <1-1"])
        // Two reserves in a row stay two: each is a duty of its own.
        let reserve = { (day: Int) in #"{"type":"ground","activityCode":{"id":"RV3","description":"RESERVE 3"},"isStandby":true,"startTime":"2026-12-0\#(day)T06:00:00Z","endTime":"2026-12-0\#(day)T14:00:00Z"}"# }
        XCTAssertEqual(try made(reserve(8) + "," + reserve(9)).ribbons(december, utc).map(\.first), [dec(8), dec(9)])
    }

    /// A flight that leaves just after midnight: the evening before has a report time, so it must never read "OFF".
    func testReportTheEveningBefore() throws {
        let trip = #"{"type":"trip","activities":[{"type":"briefing","startStation":"CMN","endStation":"CMN","startTime":"2026-12-10T23:10:00Z","endTime":"2026-12-11T00:10:00Z"},{"type":"flight-leg","flightNumber":760,"startStation":"CMN","endStation":"CDG","startTime":"2026-12-11T00:10:00Z","endTime":"2026-12-11T03:15:00Z"}]}"#
        let roster = try made(trip), evening = roster.entries(on: dec(10), utc)
        XCTAssertEqual(evening.map { "\($0.entry.title) \($0.entry.time)" }, ["Report at CMN 23:10"])
        XCTAssertEqual(evening.map(\.entry.duty), [roster.duties[0].id])
        XCTAssertEqual(evening.map(\.entry.color), [.flight])
        XCTAssertEqual(roster.rows(december, utc, today: dec(10)).first { $0.days == [dec(10)] }?.entries.map(\.title), ["Report at CMN"])
        XCTAssertEqual(roster.entries(on: dec(11), utc).map(\.entry.title), ["CMN → CDG"])
        // One hour further east both are on the 11th, and the report time goes without saying again.
        XCTAssertEqual(roster.entries(on: dec(10), paris).count, 0)
        XCTAssertEqual(roster.entries(on: dec(11), paris).map(\.entry.title), ["CMN → CDG"])
    }

    /// The app counts days with plain numbers. Apple's Calendar must agree on each of them, everywhere, also where the clocks change.
    func testDaysAgreeWithApplesCalendar() {
        for name in ["UTC", "Africa/Casablanca", "Europe/Paris", "America/New_York", "Asia/Kolkata", "Pacific/Auckland"] {
            let zone = TimeZone(identifier: name)!, calendar = Calendar.gregorian(zone)
            for n in 0..<6000 {
                // A little more than every 17 hours, for almost twelve years.
                let moment = Date(timeIntervalSince1970: 1_600_000_000.5 + Double(n) * 61_387)
                let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: moment), day = Day(moment, zone)
                guard day == Day(year: parts.year!, month: parts.month!, day: parts.day!), day.weekday == (parts.weekday! + 5) % 7, Day(day.noon, .gmt) == day else { return XCTFail("\(moment) in \(name) is not \(day)") }
            }
        }
        XCTAssertEqual(Day(Date(timeIntervalSince1970: -1), .gmt), Day(year: 1969, month: 12, day: 31))
        XCTAssertEqual(Day(year: 2028, month: 2, day: 28).next, Day(year: 2028, month: 2, day: 29))
        XCTAssertEqual(Day(year: 2100, month: 2, day: 28).next, Day(year: 2100, month: 3, day: 1))
        XCTAssertEqual(dec(14).days(to: Day(year: 2027, month: 1, day: 2)), 19)
        XCTAssertEqual(december.days.count, 31)
    }

    /// What both main pages work out for a month, with three months of flights. On an iPad this happens at every touch of a duty.
    func testAMonthIsWorkedOutQuickly() throws {
        let trips = (0..<90).map { n -> String in
            let day = Day(year: 2026, month: 11, day: 1).adding(n).name
            return flight("\(day)T08:00", "\(day)T11:05").replacingOccurrences(of: "760", with: "\(100 + n)")
        }
        let roster = try made(trips.joined(separator: ","))
        XCTAssertEqual(roster.duties.count, 90)
        func time(_ work: () -> Void) -> Double {
            let clock = ContinuousClock(), taken = clock.measure { for _ in 0..<10 { work() } }
            return Double(taken.components.attoseconds) / 1e16 + Double(taken.components.seconds) * 100
        }
        let now = time {
            _ = roster.rows(december, utc, today: dec(14))
            _ = roster.totals(december, utc)
            _ = roster.ribbons(december, utc)
        }
        // The same number of days, asked from Apple's Calendar as before.
        let before = time { for n in 0..<(31 * 90 * 4) { _ = Calendar.gregorian(.gmt).dateComponents([.year, .month, .day], from: evening + Double(n)) } }
        print("Test Case 'a month': \(String(format: "%.1f", now)) ms, the days alone took \(String(format: "%.1f", before)) ms before, passed")
        XCTAssertLessThan(now, 60)
    }

    func testTotalsAndTimeZones() throws {
        let roster = try roster()
        XCTAssertEqual(roster.totals(december, utc), Totals(block: 2446, flights: 14, free: 15))
        XCTAssertEqual(hm(2446), "40:46")
        // 22:30 UTC is 23:30 in Paris, still the 26th, and the flight back leaves at 02:10.
        XCTAssertEqual(roster.entries(on: dec(26), paris).map(\.entry.time), ["23:30 to 03:05"])
        XCTAssertEqual(roster.entries(on: dec(28), paris).map(\.entry.time), ["02:10 to 05:40"])
        // Morocco went back to GMT all year on 20 September 2026.
        XCTAssertEqual(roster.entries(on: dec(26), home).map(\.entry.time), ["22:30 to 02:05"])
        XCTAssertEqual([home.time(date("2026-06-15T12:00")), home.time(date("2026-09-21T12:00")), home.time(date("2027-06-15T12:00"))], ["13:00", "12:00", "12:00"])
        // Whole days stay on their date everywhere.
        XCTAssertEqual(roster.entries(on: dec(14), Times(zone: TimeZone(identifier: "America/New_York")!)).map(\.entry.title), ["Day off"])
    }

    func testNextDuty() throws {
        let roster = try roster()
        XCTAssertEqual(roster.next(evening)?.flight?.number, "AT 760")
        XCTAssertEqual(roster.next(date("2026-12-15T20:00"))?.flight?.number, "AT 761")
        XCTAssertEqual(roster.next(date("2026-12-18T12:00"))?.duty.title, "Reserve 3")
        // Leave is not a duty.
        XCTAssertNil(roster.next(date("2026-12-28T12:00")))
        XCTAssertEqual(["2026-12-14T17:42", "2026-12-14T18:00", "2026-12-14T18:12", "2026-12-15T06:59", "2026-12-17T07:00"].map { until(date($0), from: evening) }, ["in 42 min", "in 1 h", "in 1 h 12 min", "in 14 h", "in 3 days"])
        XCTAssertEqual(until(date("2026-12-14T19:50"), from: evening, exact: false), "in 3 h")
    }
}

final class ChangesTests: XCTestCase {
    func testMovedFlightsAreFoundOnce() throws {
        let found = try roster("changed").changes(since: roster(), now: evening)
        XCTAssertEqual(found.map(\.title), ["AT 832 moved", "AT 833 moved"])
        XCTAssertEqual(found[0].line(utc), "Sun 20 Dec, 09:00 → 09:40 UTC")
        XCTAssertEqual(found.alert(utc)?.title, "2 roster changes")
        XCTAssertEqual(found.alert(utc)?.body, "AT 832 moved, Sun 20 Dec\nAT 833 moved, Sun 20 Dec")
        XCTAssertEqual(try roster("changed").changes(since: roster("changed"), now: evening), [])
        // Once flown, a correction of its times is not news.
        XCTAssertEqual(try roster("changed").changes(since: roster(), now: date("2026-12-21T00:00")), [])
    }

    private func change(_ old: String, _ new: String) throws -> [String] { try made(new).changes(since: made(old), now: evening).map { "\($0.title) | \($0.line(utc))" } }

    func testFiveMinutesCountFourDoNot() throws {
        let old = flight("2026-12-15T08:00", "2026-12-15T11:05")
        XCTAssertEqual(try change(old, flight("2026-12-15T08:04", "2026-12-15T11:09")), [])
        XCTAssertEqual(try change(old, flight("2026-12-15T08:05", "2026-12-15T11:10")), ["AT 760 moved | Tue 15 Dec, 08:00 → 08:05 UTC"])
        XCTAssertEqual(try change(old, flight("2026-12-15T08:00", "2026-12-15T11:30")), ["AT 760 moved | Tue 15 Dec, lands 11:05 → lands 11:30 UTC"])
        XCTAssertEqual(try change(old, flight("2026-12-16T00:30", "2026-12-16T03:35")), ["AT 760 moved | Wed 16 Dec, Tue 15 08:00 → Wed 16 00:30 UTC"])
    }

    func testAddedRemovedCancelled() throws {
        let one = flight("2026-12-15T08:00", "2026-12-15T11:05"), gone = flight("2026-12-15T08:00", "2026-12-15T11:05", more: #","isCancelled":true"#)
        let reserve = #"{"type":"trip","activities":[{"type":"ground-task","isStandby":true,"startTime":"2026-12-15T06:00:00Z","endTime":"2026-12-15T14:00:00Z","activityCode":{"id":"RV3","group":"SBH"}}]}"#
        XCTAssertEqual(try change(one, gone), ["AT 760 cancelled | Tue 15 Dec, CMN → CDG, 08:00 to 11:05 UTC"])
        XCTAssertEqual(try change(one, reserve), ["Reserve 3 added | Tue 15 Dec, 06:00 to 14:00 UTC", "AT 760 removed | Tue 15 Dec, CMN → CDG, 08:00 to 11:05 UTC"])
        XCTAssertEqual(try change(gone, gone), [])
        // A flight taken off the roster after being cancelled was already told.
        XCTAssertEqual(try change(gone, reserve), ["Reserve 3 added | Tue 15 Dec, 06:00 to 14:00 UTC"])
        // A day off that fills an empty place is not a second alert.
        XCTAssertEqual(try change(one, one + #",{"type":"personal-activity","startTime":"2026-12-17T00:00:00Z","durationMinutes":1440,"activityCode":{"id":"OFF"}}"#), [])
    }

    func testReportAndPilot() throws {
        func trip(_ report: String, _ captain: String) -> String {
            #"{"type":"trip","activities":[{"type":"briefing","startStation":"CMN","startTime":"2026-12-15T\#(report):00Z","endTime":"2026-12-15T08:00:00Z"},{"type":"flight-leg","carrier":"AT","flightNumber":760,"startStation":"CMN","endStation":"CDG","dor":"x","startTime":"2026-12-15T08:00:00Z","endTime":"2026-12-15T11:05:00Z","assignedCrew":[{"crewId":"4242","surname":"ME","position":"OPL"},{"crewId":"\#(captain)","surname":"\#(captain)","position":"CDB"}]}]}"#
        }
        XCTAssertEqual(try change(trip("07:00", "ALAMI"), trip("06:30", "ALAMI")), ["AT 760: report time moved | Tue 15 Dec, 07:00 → 06:30 UTC"])
        let swap = try made(trip("07:00", "IDRISSI")).changes(since: made(trip("07:00", "ALAMI")), now: evening)
        XCTAssertEqual(swap.map(\.title), ["AT 760: crew changed"])
        XCTAssertEqual([swap[0].oldPilot, swap[0].newPilot], ["Alami", "Idrissi"])
        // Names are for the app only, never for the Lock Screen.
        XCTAssertFalse("\(swap.alert(utc)!)".contains("Alami") || "\(swap.alert(utc)!)".contains("Idrissi"))
    }

    func testCrewAndRegistration() throws {
        func crewed(_ tail: String, _ cabin: [String], start: String = "2026-12-15T08:00") -> String {
            let people = ([("4242", "OPL"), ("7001", "CDB")] + cabin.map { ($0, "CA") }).map { #"{"crewId":"\#($0.0)","surname":"N\#($0.0)","position":"\#($0.1)"}"# }.joined(separator: ",")
            return flight(start, "2026-12-15T11:05", more: #","tail":"\#(tail)","assignedCrew":[\#(people)]"#)
        }
        XCTAssertEqual(try change(crewed("CNROA", ["1", "2"]), crewed("CNRGB", ["1", "3"])), ["AT 760: crew changed | Tue 15 Dec, CMN → CDG", "AT 760: registration changed | Tue 15 Dec, CNROA → CNRGB"])
        let swap = try XCTUnwrap(made(crewed("CNROA", ["1", "3"])).changes(since: made(crewed("CNROA", ["1", "2"])), now: evening).first)
        XCTAssertEqual([swap.oldPilot, swap.newPilot], ["N2", "N3"])
        // Named for the first time is not a change, and the order does not matter.
        XCTAssertEqual(try change(crewed("", []), crewed("CNROA", ["1", "2"])), [])
        XCTAssertEqual(try change(crewed("CNROA", ["1", "2"]), crewed("CNROA", ["2", "1"])), [])
        // Nothing is news after departure. A delay told after the planned time still is.
        let old = try made(crewed("CNROA", ["1"])), gone = date("2026-12-15T08:10")
        XCTAssertEqual(try made(crewed("CNRGB", ["2"])).changes(since: old, now: gone), [])
        XCTAssertEqual(try made(crewed("CNROA", ["1"], start: "2026-12-15T09:00")).changes(since: old, now: gone).map(\.title), ["AT 760 moved"])
    }

    private func duties(_ month: String, _ days: ClosedRange<Int>, number: Int = 0) -> String {
        days.map { #"{"type":"trip","activities":[{"type":"flight-leg","carrier":"AT","flightNumber":\#(number + $0),"startStation":"CMN","endStation":"CDG","startTime":"\#(month)-\#($0)T08:00:00Z","endTime":"\#(month)-\#($0)T11:00:00Z"}]}"# }.joined(separator: ",")
    }

    func testANewMonthIsOneAlert() throws {
        let december = flight("2026-12-20T08:00", "2026-12-20T11:05"), old = try made(december), new = try made(december + "," + duties("2027-01", 10...19))
        let found = new.changes(since: old, now: evening)
        XCTAssertEqual(found.map(\.title), ["January roster is out"])
        XCTAssertEqual(found.alert(utc)?.title, "January roster is out")
        XCTAssertEqual(found.alert(utc)?.body, "10 duties, the first on Sun 10 Jan")
        // Said once: the next look finds nothing, and one more flight later is an ordinary change.
        XCTAssertEqual(new.changes(since: new, now: evening), [])
        XCTAssertEqual(try made(december + "," + duties("2027-01", 10...20)).changes(since: new, now: evening).map(\.title), ["AT 20 added"])
    }

    func testANewMonthNextToOtherNews() throws {
        // A simulator of January known before the rest, leave days of January too, and a December flight that moves in the same look.
        let simulator = #"{"type":"trip","activities":[{"type":"ground-task","startTime":"2027-01-05T08:00:00Z","endTime":"2027-01-05T12:00:00Z","isTraining":true,"activityCode":{"id":"FB","group":"SIM"}}]}"#
        let leave = #"{"type":"personal-activity","startTime":"2027-01-25T00:00:00Z","durationMinutes":1440,"activityCode":{"id":"CA"}}"#
        let known = simulator + "," + leave
        let found = try made(flight("2026-12-20T09:00", "2026-12-20T12:05") + "," + known + "," + duties("2027-01", 10...13)).changes(since: made(flight("2026-12-20T08:00", "2026-12-20T11:05") + "," + known), now: evening)
        XCTAssertEqual(found.map(\.title), ["AT 760 moved", "January roster is out"])
        XCTAssertEqual(found.alert(utc)?.title, "January roster is out")
        XCTAssertEqual(found.alert(utc)?.body, "4 duties, the first on Sun 10 Jan\nand 1 more change")
    }

    func testAChangedMonthIsNoNewMonth() throws {
        // Three more flights in the month that is running: ordinary changes.
        let old = try made(duties("2026-12", 10...16)), new = try made(duties("2026-12", 10...19))
        XCTAssertEqual(new.changes(since: old, now: evening).alert(utc)?.title, "3 roster changes")
        // One duty of the next month is not its roster yet.
        XCTAssertEqual(try made(duties("2026-12", 10...16) + "," + duties("2027-01", 10...10, number: 100)).changes(since: old, now: evening).map(\.title), ["AT 110 added"])
        // RAM was late: January had begun with nothing in it.
        XCTAssertEqual(try made(duties("2026-12", 10...16) + "," + duties("2027-01", 10...14)).changes(since: old, now: date("2027-01-02T10:00")).map(\.title), ["January roster is out"])
    }
}

final class IdeasTests: XCTestCase {
    func testWakeUp() throws {
        let duties = try roster().coming(evening).map(\.duty)
        let plan = WakePlan(report: duties[0].report, ready: 50, travel: 40, early: 10)
        XCTAssertEqual([plan.wake, plan.leave, plan.arrive].map(home.time), ["05:20", "06:10", "06:50"])
        let reminders = WakePlan.reminders(duties, ready: 50, travel: 40, early: 10, now: evening, times: paris)
        // Five duties with a report time: Paris, Brussels, Lisbon, simulator, Dakar. Not the reserve.
        XCTAssertEqual(reminders.count, 10)
        XCTAssertEqual(reminders[0], Reminder(date: date("2026-12-15T05:20"), title: "Time to wake up", body: "AT 760 to CDG. Report at 08:00, your phone's time."))
        // Between waking up and leaving, only the second one is left.
        XCTAssertEqual(WakePlan.reminders([duties[0]], ready: 50, travel: 40, early: 10, now: date("2026-12-15T05:30")).map(\.title), ["Time to leave"])
    }

    func testSaysWhichClock() {
        let day = date("2026-12-15T05:20")
        XCTAssertEqual(phoneClock(at: day, .casablanca), "Your phone's time, now the same as UTC")
        XCTAssertEqual(phoneClock(at: day, paris.zone), "Your phone's time (UTC+1), not UTC")
        XCTAssertEqual(phoneClock(at: day, TimeZone(identifier: "America/New_York")!), "Your phone's time (UTC−5), not UTC")
        XCTAssertEqual(phoneClock(at: day, TimeZone(identifier: "Asia/Kolkata")!), "Your phone's time (UTC+5:30), not UTC")
    }

    func testFamilyMessage() throws {
        let duties = try roster().duties
        XCTAssertEqual(Family.message(duties[5]), "Flying to Paris on Tuesday 15 at 08:00. One night there. Back in Casablanca on Wednesday 16 at 11:10.")
        XCTAssertEqual(Family.message(duties[7]), "Flying to Brussels on Sunday 20 at 09:00. Back in Casablanca the same day at 16:50.")
        XCTAssertEqual(Family.message(duties[6]), "Reserve 3 on Saturday 19, from 06:00 to 14:00.")
        XCTAssertEqual(Family.message(duties[10]), "Flying to Dakar on Saturday 26 at 22:30. One night there. Back in Casablanca on Monday 28 at 04:40.")
        XCTAssertEqual(Family.message(duties[11]), "Leave on Tuesday 29.")
    }

    func testWeatherInWords() {
        let expected = [
            ("GMMN 292330Z 14003KT 4000 BR FEW004 09/08 Q1024 NOSIG", "Mist, visibility 4,000 m, wind 140 at 3 kt", 9),
            ("LFPG 292330Z 21014KT 9999 OVC007 09/08 Q1018 NOSIG", "Cloud at 700 ft, wind 210 at 14 kt", 9),
            ("GMMX 150700Z 00000KT CAVOK M02/M05 Q1021", "Clear, calm", -2),
            ("EBBR 150720Z 24018G32KT 210V270 2500 +SHRA BKN012 06/05 Q0998 TEMPO 1500 TSRA", "Heavy showers, visibility 2,500 m, wind 240 at 18 kt, gusts 32", 6),
            ("LFPO 150730Z VRB02KT 0300 R06/0400N FZFG VV001 M01/M01 Q1030", "Freezing fog, visibility 300 m, wind variable at 2 kt", -1),
            ("GOBD 150700Z AUTO 35010KT 9999 NDV 24/18 Q1013", "Wind 350 at 10 kt", 24),
        ]
        for (raw, words, degrees) in expected {
            XCTAssertEqual(Metar(raw: raw).summary, words, raw)
            XCTAssertEqual(Metar(raw: raw).temperature, degrees, raw)
        }
        let answer = Data(#"[{"icaoId":"GMMN","obsTime":1798587000,"rawOb":"METAR GMMN 292330Z 14003KT 4000 BR FEW004 09/08 Q1024 NOSIG"}]"#.utf8)
        XCTAssertEqual(Weather.read(answer)["GMMN"], Metar(raw: expected[0].0, time: Date(timeIntervalSince1970: 1_798_587_000)))
        XCTAssertTrue(Weather.read(Data("down".utf8)).isEmpty)
    }

    func testHoursOverASlidingPeriod() throws {
        let flights = try roster().flights
        // Up to the evening of the 14th: 185 + 190 + 205 + 210 + 125 + 130.
        XCTAssertEqual(flights.block(from: evening.addingTimeInterval(-28 * 86400), to: evening), 1045)
        // A flight leaves the count 28 days after it started, to the minute.
        let late = date("2026-12-29T08:00")
        XCTAssertEqual(flights.block(from: late.addingTimeInterval(-28 * 86400), to: late), 2446 - 185)
        XCTAssertEqual(flights.block(from: late.addingTimeInterval(-28 * 86400 - 60), to: late), 2446)
    }

    func testColleagues() throws {
        let all = Colleague.all(try roster().flights, me: "4242", now: evening)
        XCTAssertFalse(all.contains { $0.mate.last == "Testeur" })
        let alami = try XCTUnwrap(all.first { $0.mate.last == "Alami" }), idrissi = try XCTUnwrap(all.first { $0.mate.last == "Idrissi" })
        XCTAssertEqual([alami.flown, idrissi.flown], [4, 2])
        XCTAssertEqual([alami.next?.number, idrissi.next?.number], ["AT 760", "AT 832"])
        XCTAssertEqual(alami.mate.role, "CDB")
        let groups = ["CDB", "OPL", "FO", "CC", "CA", "EF", "DH"].map { Colleague(mate: Mate(id: "1", first: "A", last: "B", position: $0)).group }
        XCTAssertEqual(groups, ["CDB", "FO", "FO", "CC", "CA", "EF", "Other"])
    }

    /// The same words as in the calendar of Roster-import.
    @MainActor func testCalendarSaysWhatRosterImportSays() throws {
        let events = AppleCalendar.events(try roster())
        let trip = events.filter { $0.start >= date("2026-12-15T00:00") && $0.start < date("2026-12-17T00:00") }
        XCTAssertEqual(trip.map(\.title), ["✈ AT760 CMN → CDG · 08:00 (OPL)", "🏨 Layover · CDG", "✈ AT761 CDG → CMN · 08:00 (OPL)"])
        XCTAssertEqual(trip.map(\.place), ["CMN", "CDG", "CDG"])
        XCTAssertEqual(trip[0].notes, "All times UTC/Zulu\nAT760  CMN → CDG  08:00–11:05  738 CNROA\n──────────\nCDB: YOUSSEF ALAMI (7001)\nOPL: SAMI TESTEUR (4242)\nCC: NADIA BENNIS (7002)")
        XCTAssertEqual(trip[1].notes, "All times UTC/Zulu\nTrip: F760_20261215_51000\nDuration: 19:25h\nHotel: Hotel Test CR7 - COCKPIT CREW BOOKING")
        func notes(_ title: String) -> String? { events.last { $0.title == title }?.notes }
        XCTAssertEqual(notes("🔁 Reserve 3 (OPL)"), "All times UTC/Zulu\nTrip: F0_20261219_51000\nDuration: 8:00h\nCode: RV3 — RESERVE 3")
        XCTAssertEqual(notes("📚 Simulator (OPL)"), "All times UTC/Zulu\nTrip: F0_20261224_51000\nDuration: 4:00h\nCode: FB — FULL FLIGHT\nCDB: YOUSSEF ALAMI (7001)\nOPL: SAMI TESTEUR (4242)\nEF: REDA LAHLOU (7009)")
        XCTAssertEqual(notes("🗓 Leave"), "All times UTC/Zulu\nDuration: 24:00h\nCode: CA — CONGE ANNUEL")
        XCTAssertEqual(events.filter(\.allDay).count, 4)
        // Late, without an aircraft or a crew yet: no empty lines. A cancelled flight is not in the calendar.
        XCTAssertEqual(AppleCalendar.events(try made(flight("2026-12-15T08:00", "2026-12-15T11:05", more: #","statusLabel":"ETD: +0:21""#))).map(\.notes), ["All times UTC/Zulu\nAT760  CMN → CDG  08:00–11:05  [ETD: +0:21]"])
        XCTAssertEqual(AppleCalendar.events(try made(flight("2026-12-15T08:00", "2026-12-15T11:05", more: #","isCancelled":true"#))), [])
    }

    /// Writes into the simulated iPhone's own calendar and reads it back.
    @MainActor func testTheIPhoneCalendarKeepsEverything() async throws {
        UserDefaults.standard.set(true, forKey: "appleCalendar")
        defer { UserDefaults.standard.removeObject(forKey: "appleCalendar") }
        let allowed = await AppleCalendar.shared.ask()
        XCTAssertTrue(allowed, "Calendar access is not granted on this simulated iPhone")
        let store = EKEventStore()
        func saved() throws -> [EKEvent] {
            store.reset()
            let calendar = try XCTUnwrap(UserDefaults.standard.string(forKey: "calendarID").flatMap(store.calendar(withIdentifier:)))
            return store.events(matching: store.predicateForEvents(withStart: date("2026-11-20T00:00"), end: date("2027-01-10T00:00"), calendars: [calendar]))
        }
        await AppleCalendar.shared.sync(try roster())
        let first = try saved(), wanted = AppleCalendar.events(try roster())
        XCTAssertEqual(first.count, wanted.count)
        for event in wanted { XCTAssertTrue(first.contains { event.matches($0) }, event.title) }
        // Nothing new: nothing is written again. Two flights moved: only those two change. Asking first makes it look for real.
        _ = await AppleCalendar.shared.ask()
        await AppleCalendar.shared.sync(try roster())
        let ids = Set(first.compactMap(\.eventIdentifier))
        XCTAssertEqual(Set(try saved().compactMap(\.eventIdentifier)), ids)
        await AppleCalendar.shared.sync(try roster("changed"))
        XCTAssertEqual(Set(try saved().compactMap(\.eventIdentifier)).intersection(ids).count, ids.count - 2)
        // On a second device iCloud has already brought the calendar: it is used, not made again. One that only has the same name is left alone.
        let made = UserDefaults.standard.string(forKey: "calendarID")
        let other = EKCalendar(for: .event, eventStore: store)
        (other.title, other.source) = ("Roster", try XCTUnwrap(store.calendar(withIdentifier: XCTUnwrap(made))).source)
        try store.saveCalendar(other, commit: true)
        let own = EKEvent(eventStore: store)
        (own.title, own.startDate, own.endDate, own.calendar) = ("Dentist", date("2026-12-15T09:00"), date("2026-12-15T10:00"), other)
        try store.save(own, span: .thisEvent, commit: true)
        UserDefaults.standard.removeObject(forKey: "calendarID")
        _ = await AppleCalendar.shared.ask()
        await AppleCalendar.shared.sync(try roster("changed"))
        XCTAssertEqual(UserDefaults.standard.string(forKey: "calendarID"), made)
        store.reset()
        XCTAssertEqual(store.calendars(for: .event).filter { $0.title == "Roster" }.count, 2)
        let left = try XCTUnwrap(store.calendar(withIdentifier: other.calendarIdentifier))
        XCTAssertEqual(store.events(matching: store.predicateForEvents(withStart: date("2026-12-01T00:00"), end: date("2026-12-31T00:00"), calendars: [left])).map(\.title), ["Dentist"])
        try store.removeCalendar(left, commit: true)
        await AppleCalendar.shared.remove()
        // Turned off: nothing is written any more, and no calendar is made.
        UserDefaults.standard.set(false, forKey: "appleCalendar")
        await AppleCalendar.shared.sync(try roster())
        XCTAssertNil(UserDefaults.standard.string(forKey: "calendarID"))
    }

    func testSharedFolderNameFromTheSignature() {
        let profile = Data([0x30, 0x82]) + Data(#"<?xml version="1.0"?><plist version="1.0"><dict><key>Entitlements</key><dict><key>com.apple.security.application-groups</key><array><string>group.com.zbakh.ramroster.ABC123</string></array></dict></dict></plist>"#.utf8) + Data([0, 1])
        XCTAssertEqual(SharedBox.groups(inProfile: profile), ["group.com.zbakh.ramroster.ABC123"])
        XCTAssertEqual(SharedBox.groups(inProfile: Data("nothing".utf8)), [])
    }
}

final class LooksTests: XCTestCase {
    /// As in Ma Paie: one turn a second, then the arrow slows down and finishes its turn, without a jump.
    func testTheArrowFinishesItsTurn() {
        var turn = RefreshIcon.Turn(began: evening)
        XCTAssertEqual(turn.angle(at: evening + 0.5), 180, accuracy: 0.01)
        let end = evening + 1.25
        turn.ended = end
        XCTAssertEqual(turn.rest, 270 * 0.0042, accuracy: 0.001)
        let path = (0...50).map { turn.angle(at: end + turn.rest * Double($0) / 50) }
        XCTAssertEqual(path[0], 90, accuracy: 0.5)
        XCTAssertEqual(path, path.sorted())
        XCTAssertEqual(path[50], 360, accuracy: 0.01)
        XCTAssertEqual((turn.angle(at: end + 0.01) - 90) / 0.01, 360, accuracy: 30, "It starts to slow down from full speed")
        // Almost home: it takes one more turn rather than stopping short.
        turn.ended = evening + 0.95
        XCTAssertEqual(turn.angle(at: evening + 10), 720, accuracy: 0.01)
    }

    @MainActor private func home(_ face: some View, _ width: CGFloat, _ height: CGFloat = 158, margin: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return face.padding(margin).frame(width: width, height: height).background(GlassBack()).clipShape(shape).containerShape(shape)
    }

    /// Report, then departure, then landing, then the flight home, all from what was saved before the app was closed.
    func testTheWidgetFollowsTheDay() throws {
        let coming = try roster().coming(evening), saved = WidgetRoster(coming, evening, utc: true)
        XCTAssertEqual(saved.items.prefix(2).map(\.number), ["AT 760", "AT 761"])
        func at(_ text: String) throws -> DutyNow { DutyNow(item: try XCTUnwrap(saved.next(date(text))), date: date(text), times: utc) }
        let before = try at("2026-12-14T17:00")
        XCTAssertEqual([before.name, before.time, before.wait, before.detail], ["Report", "07:00", "in 14 h", "Tomorrow, dep. 08:00"])
        XCTAssertEqual(before.left, "14 h", "The ring leaves \"in\" out")
        XCTAssertEqual(before.done, 9.0 / 24, accuracy: 0.001, "The ring closes over the 24 hours before take-off")
        XCTAssertEqual(try at("2026-12-14T07:00").done, 0)
        XCTAssertEqual(before.place, 0.5)
        XCTAssertEqual([before.tag, countdown(to: before.lockTime, from: evening), before.lockDate], ["TMRW", "15h 0m", "15 Dec, 08:00 UTC"], "The Lock Screen counts to take-off")
        let reported = try at("2026-12-15T07:30")
        XCTAssertEqual([reported.name, reported.time, reported.wait, reported.detail], ["Departure", "08:00", "in 30 min", "AT 760, lands 11:05"])
        XCTAssertEqual(reported.done, 23.5 / 24, accuracy: 0.001, "It does not start again at report")
        let flying = try at("2026-12-15T09:32")
        XCTAssertEqual([flying.name, flying.time], ["Arrival", "11:05"])
        XCTAssertEqual(flying.place, 0.497, accuracy: 0.001)
        XCTAssertEqual(flying.done, 0.497, accuracy: 0.001)
        XCTAssertEqual([flying.tag, countdown(to: flying.lockTime, from: flying.date), flying.lockDate], ["LANDS", "1h 33m", "15 Dec, 11:05 UTC"])
        let now = date("2026-12-30T02:03"), leaves = date("2026-12-31T16:00")
        XCTAssertEqual([countdown(to: leaves, from: now), countdown(to: leaves, from: now, minutes: false), until(leaves, from: now)], ["1d 13h 57m", "1d 13h", "in 38 h"])
        let layover = try at("2026-12-15T20:00")
        XCTAssertEqual([layover.route, layover.name, layover.time], ["CDG → CMN", "Report", "07:00"])
        let whole = DutyNow(item: .init(title: "Medical", number: "", from: "", to: "", report: date("2026-12-16T00:00"), start: date("2026-12-16T00:00"), end: date("2026-12-17T00:00"), allDay: true), date: evening, times: utc)
        XCTAssertEqual([whole.name, whole.time, whole.detail, whole.tag, whole.lockDate], ["Wed 16", "All day", "", "WED", "16 Dec"])
    }

    /// Green, orange from six hours before report, red from two hours before report until take-off, then blue.
    func testTheWidgetChangesColour() throws {
        let saved = WidgetRoster(try roster().coming(evening), evening, utc: true)
        let steps: [(String, DutyNow.Stage)] = [("14T17:00", .calm), ("15T00:59", .calm), ("15T01:00", .soon), ("15T04:59", .soon), ("15T05:00", .near), ("15T07:59", .near), ("15T08:00", .running), ("15T11:04", .running)]
        for (moment, stage) in steps {
            let time = date("2026-12-" + moment)
            XCTAssertEqual(DutyNow(item: try XCTUnwrap(saved.next(time)), date: time, times: utc).stage, stage, moment)
        }
        // A new picture is ready at each change, also when the duty is more than a day away.
        let moments = saved.moments(from: evening)
        for change in ["15T01:00", "15T05:00", "15T07:00", "15T08:00", "15T11:05"] { XCTAssertTrue(moments.contains(date("2026-12-" + change)), change) }
        XCTAssertTrue(saved.moments(from: date("2026-12-14T02:00")).contains(date("2026-12-15T01:00")))
        XCTAssertEqual(moments, moments.sorted())
        XCTAssertEqual(moments.first, evening)
        let whole = DutyNow(item: .init(title: "Medical", number: "", from: "", to: "", report: date("2026-12-15T00:00"), start: date("2026-12-15T00:00"), end: date("2026-12-16T00:00"), allDay: true), date: date("2026-12-14T23:00"), times: utc)
        XCTAssertEqual(whole.stage, .calm, "A whole day has no time to hurry for")
    }

    func testThePlaneFollowsTheRealFlight() throws {
        let leg = try XCTUnwrap(try roster().flights.first { $0.number == "AT 760" })
        XCTAssertNil(leg.progress(evening))
        XCTAssertEqual(try XCTUnwrap(leg.progress(date("2026-12-15T09:32"))), 0.497, accuracy: 0.001)
        XCTAssertNil(leg.progress(date("2026-12-15T11:05")))
        let curve = RouteArc.Curve(size: CGSize(width: 130, height: 38), dot: 7, plane: 19)
        XCTAssertEqual([curve.point(0).x, curve.point(0.5).x, curve.point(1).x], [3.5, 65, 126.5])
        XCTAssertEqual(curve.point(0.5).y, 9.5, accuracy: 0.01)
        XCTAssertTrue(curve.angle(0.1).degrees < -10 && abs(curve.angle(0.5).degrees) < 0.01 && curve.angle(0.9).degrees > 10)
    }

    /// Pictures of every widget shape, to look at.
    @MainActor func testPicturesOfTheWidgets() throws {
        let duties = try roster().coming(evening).map(\.duty)
        let flight = try XCTUnwrap(duties.first?.flights.first), report = duties[0].report
        let full = WidgetRoster(utc: true, items: [.init(title: duties[0].title, number: flight.number, from: flight.from, to: flight.to, report: report, start: flight.start, end: flight.end)])
        let reserve = WidgetRoster(utc: true, items: [.init(title: "Reserve 3", number: "", from: "CMN", to: "", report: report, start: report, end: report.addingTimeInterval(28800))])
        for scheme in [ColorScheme.light, .dark] {
            let page = VStack(spacing: 14) {
                ForEach([full, reserve, WidgetRoster(utc: true, items: [])], id: \.items.first?.title) { roster in
                    HStack(spacing: 14) {
                        self.home(DutyFace(roster: roster, date: evening, family: .systemSmall), 158)
                        self.home(DutyFace(roster: roster, date: evening, family: .systemMedium), 338)
                        self.home(RingFace(roster: roster, date: evening), 158, margin: 0)
                        VStack(spacing: 14) {
                            DutyFace(roster: roster, date: evening, family: .accessoryRectangular).frame(width: 160, height: 72)
                            DutyFace(roster: roster, date: evening, family: .accessoryCircular).frame(width: 76, height: 76).background(.white.opacity(0.2), in: Circle())
                        }
                        .environment(\.colorScheme, .dark).foregroundStyle(.white)
                    }
                }
                // The smallest iPad's sizes: 20, 5 and 1 hour before report, before departure and in flight.
                ForEach(["2026-12-14T11:00", "2026-12-15T02:00", "2026-12-15T06:00", "2026-12-15T07:20", "2026-12-15T10:20"], id: \.self) { moment in
                    HStack(spacing: 14) {
                        self.home(DutyFace(roster: full, date: date(moment), family: .systemSmall), 141, 141)
                        self.home(DutyFace(roster: full, date: date(moment), family: .systemMedium), 305, 141)
                        self.home(RingFace(roster: full, date: date(moment)), 141, 141, margin: 0)
                        DutyFace(roster: full, date: date(moment), family: .accessoryRectangular).frame(width: 160, height: 72).environment(\.colorScheme, .dark).foregroundStyle(.white)
                    }
                }
            }
            .padding(24).background(LinearGradient(colors: [.indigo, .teal, .orange], startPoint: .top, endPoint: .bottom)).environment(\.colorScheme, scheme)
            let drawer = ImageRenderer(content: page)
            drawer.scale = 2
            let picture = XCTAttachment(image: try XCTUnwrap(drawer.uiImage))
            picture.name = "60 widgets \(scheme == .dark ? "dark" : "light")"
            picture.lifetime = .keepAlways
            add(picture)
        }
    }

    /// The sky is drawn once for a width, not again by every page and bar that shows it.
    @MainActor func testTheSkyIsDrawnOnce() {
        XCTAssertTrue(SkyPicture.of(1194, dark: false) === SkyPicture.of(1194, dark: false))
        XCTAssertFalse(SkyPicture.of(1194, dark: false) === SkyPicture.of(1194, dark: true))
    }

    /// iOS moves the light, the dots and the plane. They stand still when asked to, and start again after a change of size.
    @MainActor func testIOSMovesTheRedCard() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        let plane = PlaneView(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        plane.show(19, .white, true)
        plane.sway = 1
        for view in [LightsView(frame: CGRect(x: 0, y: 0, width: 370, height: 220)), DotsView(frame: CGRect(x: 0, y: 0, width: 130, height: 38)), plane] as [MovingView] {
            func moving() -> Bool {
                view.layoutIfNeeded()
                return (view.layer.sublayers ?? []).allSatisfy { !($0.animationKeys() ?? []).isEmpty }
            }
            window.addSubview(view)
            XCTAssertFalse(moving(), "\(type(of: view)) moves without being asked")
            view.moves = true
            XCTAssertTrue(moving(), "\(type(of: view)) stands still")
            view.frame.size.width += 50
            XCTAssertTrue(moving(), "\(type(of: view)) stops when its size changes")
            view.moves = false
            XCTAssertFalse(moving(), "\(type(of: view)) does not stop")
        }
    }

    func testReadsOnlyReports() {
        XCTAssertNil(ReportTable.timetable("<h1>Maintenance</h1>"))
        XCTAssertNil(ReportTable.crew("<h1>Maintenance</h1>"))
        XCTAssertEqual(ReportTable.timetable("<table><tr><th>Flight</th><th>STD (UTC)</th></tr></table>"), [])
        XCTAssertEqual(["738", "7M8", "7M4", "73H", "788", "E90", "AT7"].map(Reach.family), ["737", "737", "737", "737", "787", "Embraer", "ATR"])
        XCTAssertEqual(["CDB", "OPL", "FO", "EF", "CC", "CA"].map(Reach.isCabin), [false, false, false, false, true, true])
    }

    /// The sky behind an open duty: blue at the top, then the page's own white or black.
    @MainActor func testTheSky() throws {
        for scheme in [ColorScheme.light, .dark] {
            for (device, width, height) in [("iPhone", 402.0, 700.0), ("iPad", 1194.0, 834.0)] {
                func draw(_ height: Double) throws -> UIImage {
                    try XCTUnwrap(ImageRenderer(content: Sky().frame(width: width, height: height).environment(\.colorScheme, scheme)).uiImage)
                }
                let whole = try draw(height), strip = try draw(110), name = "61 sky \(device) \(scheme == .dark ? "dark" : "light")"
                let picture = XCTAttachment(image: whole)
                (picture.name, picture.lifetime) = (name, .keepAlways)
                add(picture)
                let top = try color(whole, 4, 1), bottom = try color(whole, 4, height - 4)
                XCTAssertGreaterThan(top[2], top[0] + 25, "\(name) is not blue at the top")
                for value in bottom { XCTAssertEqual(value, scheme == .dark ? 0 : 244, accuracy: 6, "\(name) does not end in the colour of the page") }
                // The bar at the top draws its own strip of sky over the page: it must fit what is under it.
                for x in stride(from: 10, to: width, by: 37) {
                    for y in [5.0, 30, 60, 80] {
                        for (a, b) in zip(try color(whole, x, y), try color(strip, x, y)) { XCTAssertEqual(a, b, accuracy: 4, "\(name) at \(x), \(y)") }
                    }
                }
            }
        }
    }

    /// Red, green and blue of one point.
    private func color(_ image: UIImage, _ x: Double, _ y: Double) throws -> [Int] {
        let whole = try XCTUnwrap(image.cgImage), point = try XCTUnwrap(whole.cropping(to: CGRect(x: Int(x), y: Int(y), width: 1, height: 1)))
        let paper = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        paper.draw(point, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(paper.data).assumingMemoryBound(to: UInt8.self)
        return (0..<3).map { Int(bytes[$0]) }
    }
}

/// Signs in to the made-up portal of .github/portal.py, which must be running.
final class PortalTests: XCTestCase {
    private let site = Site(roster: URL(string: "http://localhost:8765/access/rs/crew/roster/v1")!, login: URL(string: "http://localhost:8766/")!)
    private let good = "good \"word' of\\pass&=+"

    private func control(_ words: String) async throws -> [String: Any] {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://localhost:8765/control?\(words)")!)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func problem(_ portal: Portal, _ login: Login?) async -> PortalError? {
        do { _ = try await portal.fetch(login); return nil } catch { return error as? PortalError }
    }

    func testReadsTheForms() {
        let portal = URL(string: "https://portal.test/a")!, sign = URL(string: "https://login.test/adfs/ls/")!
        XCTAssertEqual(WebPage(#"<BODY Onload="go()"><FORM METHOD="POST" ACTION="https://login.test/adfs/ls/"><INPUT TYPE="HIDDEN" NAME="SAMLRequest" VALUE="a+b/&#61;"><INPUT TYPE='HIDDEN' NAME='RelayState' VALUE='r&amp;1'>"#, at: portal),
                       .relay(WebForm(action: sign, fields: [["SAMLRequest", "a+b/="], ["RelayState", "r&1"]])))
        XCTAssertEqual(WebPage(#"<form id="loginForm" action="/adfs/ls/?id=1&amp;x=2"><span id="errorText"> Mot de passe <b>refus&#233;</b> </span><input name="UserName" type="email"><input name="Password" type="password"><input type="checkbox" name="Kmsi" value="true"><input type="hidden" name="AuthMethod" value="FormsAuthentication"></form><form id="options"><input type="hidden" name="AuthMethod"></form>"#, at: sign),
                       .login(WebForm(action: URL(string: "https://login.test/adfs/ls/?id=1&x=2")!, fields: [["AuthMethod", "FormsAuthentication"]]), error: "Mot de passe refusé"))
        XCTAssertEqual(WebPage("<form><input name=code></form>", at: sign), .other)
    }

    func testTrustsOnlyRam() {
        for bad in ["http://adfs.royalairmaroc.com/", "https://adfs.royalairmaroc.com.evil.test/", "https://adfs.royalairmaroc.com:444/", "https://evil.test/adfs.royalairmaroc.com", "https://adfs.royalairmaroc.com@evil.test/"] {
            XCTAssertFalse(Site.ram.trusts(URL(string: bad)), bad)
        }
        XCTAssertTrue(Site.ram.isLogin(URL(string: "https://adfs.royalairmaroc.com/adfs/ls/?x=1")))
        XCTAssertFalse(Site.ram.isLogin(Site.ram.roster))
    }

    func testSignsInOnceAndStaysSignedIn() async throws {
        _ = try await control("reset")
        let portal = Portal(site: site), login = Login(user: "sami", password: good)
        let roster = try await portal.fetch(login)
        XCTAssertEqual(roster.duties.count, 14)
        _ = try await portal.fetch(login)
        let state = try await control("mode=ok")
        XCTAssertEqual(state["tries"] as? Int, 1, "The second look must use the open session")
    }

    /// The timetable and the crews, asked for as the Reports page does, with the sign-in on the way.
    func testTheFlightsOfAReserve() async throws {
        _ = try await control("reset")
        let portal = Portal(site: site), login = Login(user: "sami", password: good)
        let forms = try await portal.reportForms(login)
        XCTAssertEqual(forms.map(\.title), ["Crew on flight", "Timetable"])
        let roster = try await portal.fetch(login)
        let reserve = try XCTUnwrap(roster.duties.last { $0.kind == .standby }), reach = Reach(roster, flights: roster.flights)
        XCTAssertEqual(reach, Reach(seat: "FO", families: ["737"]))
        let all = try await portal.timetable(forms, from: Day(reserve.start, .gmt), to: Day(reserve.end, .gmt).next, at: "CMN", login)
        XCTAssertEqual(all.count, 8)
        // From the start of the reserve to 1 h 45 after its end, and only the 737.
        let mine = reach.flights(all, for: reserve, now: reserve.start.addingTimeInterval(-86400))
        XCTAssertEqual(mine.map { "\($0.number) \($0.to) \($0.aircraft)" }, ["780 CDG 738", "970 MAD 7M8", "401 RAK 738", "930 GVA 7M4"])
        XCTAssertEqual(reach.flights(all, for: reserve, now: mine[1].start.addingTimeInterval(60)).map(\.number), ["401", "930"], "A flight that has left is no longer possible")

        let crew = try await portal.crew(forms, of: mine[0], login)
        XCTAssertEqual(crew.map { "\($0.mate.role) \($0.mate.name) \($0.id) \($0.tag)" }, ["CDB Chraibi Salma 7011 TRI", "FO Berrada Adam 7010 ", "CC Bennis Nadia 7002 ", "CA Tazi Karim 7003 ", "CA Fassi Lina 7004 "])
        XCTAssertEqual(reach.colleagues(crew).map(\.id), ["7011", "7010"])
        XCTAssertEqual(Reach(seat: "CA").colleagues(crew).map(\.id), ["7002", "7003", "7004"])
        XCTAssertEqual(reach.sameSeat(crew).map(\.id), ["7010"])
        let nobody = try await portal.crew(forms, of: mine[3], login)
        XCTAssertEqual(nobody, [])
        let state = try await control("mode=ok")
        XCTAssertEqual(state["tries"] as? Int, 1, "The reports must use the open session")
    }

    /// Flights and crews as the page gets them: asked for once, still there when the app opens again, then asked for anew, and gone after the reserve.
    @MainActor func testThePossibleFlightsAreKeptUntilTheReserveIsOver() async throws {
        _ = try await control("reset")
        let portal = Portal(site: site), login = Login(user: "sami", password: good)
        let roster = try await portal.fetch(login)
        let reserve = try XCTUnwrap(roster.duties.last { $0.kind == .standby }), reach = Reach(roster, flights: roster.flights), key = PossibleFlights.key(reserve)
        let before = reserve.start.addingTimeInterval(-3600)
        func reports() async throws -> Int? { try await control("mode=ok")["reports"] as? Int }
        let possible = PossibleFlights { before }
        possible.clear()
        defer { possible.clear() }
        // The look ahead and the page at the same moment share one request.
        async let ahead = possible.prepare(reserve, portal, login)
        await possible.look(reserve, reach, portal, login)
        let trouble = await ahead
        XCTAssertNil(trouble)
        XCTAssertNil(possible.problems[key])
        let look = try XCTUnwrap(possible.looks[key]), mine = reach.flights(look.flights, for: reserve, now: before)
        XCTAssertEqual(mine.map { look.crews[$0.id]?.seats.count }, [2, 3, 1, 0])
        XCTAssertEqual(mine.filter { look.crews[$0.id].map(reach.misses) == true }.map(\.number), ["401"], "Only the flight with a crew but no FO. The one without any crew is not known")
        let tries = try await control("mode=ok")["tries"] as? Int
        XCTAssertEqual(tries, 1, "One sign-in")
        var asked = try await reports()
        XCTAssertEqual(asked, 5, "One timetable and four crews")

        // Again at once: nothing is asked for, except by hand.
        await possible.look(reserve, reach, portal, login)
        asked = try await reports()
        XCTAssertEqual(asked, 5)
        await possible.look(reserve, reach, portal, login, again: true)
        asked = try await reports()
        XCTAssertEqual(asked, 10)

        // The app is closed and opened again. The results are there, also while RAM does not answer, and then they are asked for anew.
        let later = PossibleFlights { before.addingTimeInterval(60) }
        func seats(_ one: PossibleFlights) -> [Int?] { mine.map { one.looks[key]?.crews[$0.id]?.seats.count } }
        XCTAssertEqual(seats(later), [2, 3, 1, 0])
        await later.look(reserve, reach, Portal(site: Site(roster: URL(string: "http://localhost:1/access/rs/crew/roster/v1")!, login: site.login)), login)
        XCTAssertNotNil(later.problems[key])
        XCTAssertEqual(seats(later), [2, 3, 1, 0])
        await later.look(reserve, reach, portal, login)
        XCTAssertNil(later.problems[key])
        XCTAssertEqual(later.busy[key], 0)
        asked = try await reports()
        XCTAssertEqual(asked, 15)

        // The clock of the phone was set back in the meantime: what seems to come from the future is asked for again too.
        let earlier = PossibleFlights { before.addingTimeInterval(-600) }
        await earlier.look(reserve, reach, portal, login)
        asked = try await reports()
        XCTAssertEqual(asked, 20)

        // Once the last flight can have left, no name stays on the phone.
        let file = URL.applicationSupportDirectory.appending(path: "Roster/\(PossibleFlights.file)")
        XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).lowercased().contains("chraibi"))
        let over = PossibleFlights { reserve.end.addingTimeInterval(Reach.after + 1) }
        XCTAssertTrue(over.looks.isEmpty)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).lowercased().contains("chraibi"))
    }

    func testAWrongPasswordIsSentOnce() async throws {
        _ = try await control("reset")
        let portal = Portal(site: site)
        var login = Login(user: "sami", password: "wrong")
        let first = await problem(portal, login)
        XCTAssertEqual(first, .refused("Incorrect user ID or password."))
        login.refused = true
        let second = await problem(portal, login)
        XCTAssertEqual(second, .refused(""))
        let state = try await control("mode=ok")
        XCTAssertEqual(state["tries"] as? Int, 1)
    }

    func testOtherAnswers() async throws {
        _ = try await control("reset")
        let login = Login(user: "sami", password: good), portal = Portal(site: site)
        _ = try await portal.fetch(login)
        _ = try await control("mode=down")
        let down = await problem(portal, login)
        _ = try await control("mode=empty")
        let empty = await problem(portal, login)
        _ = try await control("mode=code")
        let code = await problem(Portal(site: site), login)
        let out = await problem(Portal(site: site), nil)
        let nobody = Site(roster: URL(string: "http://localhost:9/")!, login: site.login)
        let offline = await problem(Portal(site: nobody), login)
        _ = try await control("reset")
        XCTAssertEqual([down, empty, code, out, offline], [.unavailable, .empty, .needsYou, .signedOut, .offline])
    }
}

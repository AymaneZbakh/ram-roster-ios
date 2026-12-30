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
        XCTAssertEqual(trip.steps[2].hotel, "Crew Hotel Paris")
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

    func testRefusesWhatIsNotARoster() {
        for text in ["", "<html>", #"{"error":"maintenance"}"#, #"{"entity":{}}"#, "[]"] { XCTAssertThrowsError(try Roster(portal: Data(text.utf8)), text) }
    }

    func testMonthDayByDay() throws {
        let rows = try roster().rows(december, utc, today: dec(14))
        XCTAssertEqual(rows.map { $0.days.count == 1 ? "\($0.days[0].day)" : "\($0.days[0].day)-\($0.days.last!.day)" },
                       ["1", "2", "3-5", "6", "7", "8", "9", "10", "11", "12-13", "14", "15", "16", "17-18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29-31"])
        func titles(_ day: Int) -> [String] { rows.first { $0.days.contains(dec(day)) }!.entries.map { "\($0.title) \($0.note) \($0.time) \($0.length)".trimmingCharacters(in: .whitespaces) } }
        XCTAssertEqual(titles(4), ["No duty"])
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
        XCTAssertEqual((2...6).map { roster.band(on: dec($0), utc).map { "\($0.tag) \($0.starts) \($0.ends)" } }, ["JFK true false", "JFK false false", "JFK false false", "JFK false false", "JFK false true"])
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
        XCTAssertEqual(swap.map(\.title), ["AT 760: other pilot changed"])
        XCTAssertEqual([swap[0].oldPilot, swap[0].newPilot], ["Alami", "Idrissi"])
        // Names are for the app only, never for the Lock Screen.
        XCTAssertFalse("\(swap.alert(utc)!)".contains("Alami") || "\(swap.alert(utc)!)".contains("Idrissi"))
    }

    func testANewMonthIsOneAlert() throws {
        let january = (10...19).map { #"{"type":"trip","activities":[{"type":"flight-leg","carrier":"AT","flightNumber":\#($0),"startStation":"CMN","endStation":"CDG","startTime":"2027-01-\#($0)T08:00:00Z","endTime":"2027-01-\#($0)T11:00:00Z"}]}"# }.joined(separator: ",")
        let alert = try made(january).changes(since: made(flight("2026-12-01T08:00", "2026-12-01T11:05")), now: evening).alert(utc)
        XCTAssertEqual(alert?.title, "10 roster changes")
        XCTAssertEqual(alert?.body, "AT 10 added, Sun 10 Jan\nAT 11 added, Mon 11 Jan\nAT 12 added, Tue 12 Jan\nand 7 more")
    }
}

final class IdeasTests: XCTestCase {
    func testWakeUp() throws {
        let duties = try roster().coming(evening).map(\.duty)
        let plan = WakePlan(report: duties[0].report, ready: 50, travel: 50)
        XCTAssertEqual([home.time(plan.wake), home.time(plan.leave)], ["05:20", "06:10"])
        let reminders = WakePlan.reminders(duties, ready: 50, travel: 50, now: evening, times: paris)
        // Five duties with a report time: Paris, Brussels, Lisbon, simulator, Dakar. Not the reserve.
        XCTAssertEqual(reminders.count, 10)
        XCTAssertEqual(reminders[0], Reminder(date: date("2026-12-15T05:20"), title: "Time to wake up", body: "AT 760 to CDG. Report at 08:00, your phone's time."))
        // Between waking up and leaving, only the second one is left.
        XCTAssertEqual(WakePlan.reminders([duties[0]], ready: 50, travel: 50, now: date("2026-12-15T05:30")).map(\.title), ["Time to leave"])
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
        XCTAssertEqual(alami.mate.role, "Captain")
    }

    @MainActor func testCalendarHasNoNames() throws {
        let events = AppleCalendar.events(try roster())
        XCTAssertEqual(events.filter { $0.start >= date("2026-12-15T00:00") && $0.start < date("2026-12-17T00:00") }.map(\.title), ["AT 760 CMN → CDG", "Layover Paris", "AT 761 CDG → CMN"])
        XCTAssertEqual(events.filter(\.allDay).count, 4)
        for name in ["Alami", "Bennis", "Tazi", "4242"] { XCTAssertFalse(events.contains { $0.title.localizedCaseInsensitiveContains(name) }) }
    }

    func testSharedFolderNameFromTheSignature() {
        let profile = Data([0x30, 0x82]) + Data(#"<?xml version="1.0"?><plist version="1.0"><dict><key>Entitlements</key><dict><key>com.apple.security.application-groups</key><array><string>group.com.zbakh.ramroster.ABC123</string></array></dict></dict></plist>"#.utf8) + Data([0, 1])
        XCTAssertEqual(SharedBox.groups(inProfile: profile), ["group.com.zbakh.ramroster.ABC123"])
        XCTAssertEqual(SharedBox.groups(inProfile: Data("nothing".utf8)), [])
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

import XCTest
@testable import RAMRoster

private func date(_ text: String) -> Date { portalDate(text + ":00Z")! }
private let evening = date("2026-12-14T17:00")
private let sami = Mate(id: "4242", first: "Sami", last: "Testeur", position: "OPL"), youssef = Mate(id: "7001", first: "Youssef", last: "Alami", position: "CDB")

/// The numbers of the crew. Everybody and every number here is made up.
final class CrewTests: XCTestCase {
    /// The trip to Paris of 15 December, as the phone of one of its crew has it.
    private func paris(_ crew: String = "4242") throws -> Roster {
        let file = try XCTUnwrap(Bundle(for: CrewTests.self).url(forResource: "roster", withExtension: "json"))
        var roster = try Roster(portal: Data(contentsOf: file))
        roster.duties = [roster.duties[5]]
        roster.crewId = crew
        return roster
    }

    private func card(_ crew: String, _ phone: String, made: Int = 1) throws -> ContactCard {
        ContactCard(crew: crew, phone: try XCTUnwrap(PhoneNumber(phone)), email: "", whatsApp: true, made: made)
    }

    /// A phone with nothing on it yet.
    @MainActor private func phone(_ name: String, _ net: PretendCrew) -> CrewBook {
        CrewBook(files: "test-" + name) { nil }.clear()
        // What an earlier test left to take back is no business of this one.
        Disk.remove("test-\(name)-left.json")
        return CrewBook(files: "test-" + name) { net.service }
    }

    func testPhoneNumbers() throws {
        let good = [
            "06 00 00 00 01": "+212600000001", "0600-000-001": "+212600000001", "600000001": "+212600000001", "+212 6 00 00 00 01": "+212600000001", "00212600000001": "+212600000001",
            "212600000001": "+212600000001", "+212 06 00 00 00 01": "+212600000001", "+212 (0)6 00 00 00 01": "+212600000001", "\u{202A}+212 600-000001\u{202C}": "+212600000001",
            "+33 6 00 00 00 01": "+33600000001", "0033600000001": "+33600000001", "+1 202 555 0100": "+12025550100", "٠٦٠٠٠٠٠٠٠١": "+212600000001",
        ]
        for (typed, full) in good { XCTAssertEqual(PhoneNumber(typed)?.full, full, typed) }
        for typed in ["", "06", "06 00 00 00 0", "06 00 00 00 001", "+", "+0600000001", "+212 6 00", "+212 6 00 00 00 001", "call me", "06OOOOOOOO", "1234567890123456"] { XCTAssertNil(PhoneNumber(typed), typed) }
        XCTAssertEqual(["0600000001", "+33600000001", "+12025550100"].compactMap { PhoneNumber($0)?.shown }, ["+212 6 00 00 00 01", "+33 6 00 00 00 01", "+12025550100"])
        let phone = try XCTUnwrap(PhoneNumber("0600000001"))
        XCTAssertEqual([phone.call, phone.message, phone.whatsApp].map(\.absoluteString), ["tel:+212600000001", "sms:+212600000001", "https://wa.me/212600000001"])
        // What was shown can be saved again as it is.
        XCTAssertEqual(PhoneNumber(phone.shown), phone)
        XCTAssertThrowsError(try JSONDecoder().decode([PhoneNumber].self, from: Data(#"["tel:1,*31#"]"#.utf8)))
    }

    func testEmails() {
        for good in ["sami@example.com", "s.testeur@mail.example.com"] { XCTAssertTrue(ContactCard.isEmail(good), good) }
        for bad in ["", "sami", "4242", "sami@ram", "a@b.c?subject=x", "a b@c.de"] { XCTAssertFalse(ContactCard.isEmail(bad), bad) }
    }

    /// The same words and results as in service/test.mjs, where another program worked them out.
    func testTheLockIsTheSameEverywhere() throws {
        let words = "AT 760-15DEC2026-CMN|4242 TESTEUR SAMI,7001 ALAMI YOUSSEF,7002 BENNIS NADIA,7003 TAZI KARIM,7004 FASSI LINA"
        XCTAssertEqual(Shift.all(try paris(), now: evening).map(\.words).first { $0.hasPrefix("AT 760-") }, words)
        let lock = CrewLock(words: words)
        XCTAssertEqual(lock.slot, "4328eadaf0f3a27a3a800b9c5054c2b5c894921a950041cb79bab78b4401d130")
        XCTAssertEqual(lock.key.map { String(format: "%02x", $0) }.joined(), "1b0a31cb24d714f5e64211d6d40bc431086327661874dc7f651fcce5bcdef96e")
        let box = "AAECAwQFBgcICQoLciEafkMzUuMW8w2SeNePdwsABYJbA6DI/RVYr13GxeLNrVjFMYfno+fI0CX531EpO9YIUy3kuS8SuIpRncJ0MJiRCmzkTNBcl8+4OVaPRKv1XEEUi1S232UVRcLJOX1m+cwjz21ye4LT6NaW2Gtnyy0HGcc1uYU4Beg/zgBaVxgao2odDyE2/T1TGPBvNl++5epB+36/mXKzsU1Tc/E0asrATIqWnWfCFFNoiQF3dCtqLA0OwSnS++dWw864Uhqy5eX+VrD+JchmrXBUTQxGNIjA+NYj2ZDkrrmZ+PmMddXeTFfhJcW01wR1Zb5me8xnuWCMyKs/BYFyAkZDUQPI7hpUrQqLQuD+4oAFkZKJf4TNJ53KYf82Oyjfya3ee2D9jIi6Y/8K0AuEBBj8kxooCRRbKBdNW9q+xK332CZ0EJoRUJbO9Dpp0Aca0wHpCgABLA3gGrcmRcHM20mbRCtvKjg3U+GdLrKcG7fN67xOhceLt+6S0mMP4XUEO7mLXVlP+Ub+Fl3Pn2vjJvgYP1+LVJE/XDbeGqRbmZZ24PHrB7FX8Un8pgw5dC+6CjPDgjLU3iSSI8Ge2iWoh3chltk87NrgbvmvO3OaOjwvK31+iRdZd6C9nQJbeRs2/DGC8hA0RY+QZ3gEXQ3Fo5D0ajde6FJcWBZJJBMB4FTAsrobJdZcLwgJTb5T+1aZoMJkJavV"
        XCTAssertEqual(lock.open(box), ContactCard(crew: "7001", phone: try XCTUnwrap(PhoneNumber("+212600000002")), email: "youssef@example.com", whatsApp: true, made: 1_797_250_000))
        XCTAssertNil(CrewLock(words: words.replacingOccurrences(of: "7003", with: "7009")).open(box))
    }

    func testEveryCardHasTheSameLength() throws {
        let lock = CrewLock(words: "a")
        var one = try card("4242", "0600000001")
        for email in ["", "sami@example.com", String(repeating: "a", count: 600) + "@example.com"] {
            one.email = email
            XCTAssertEqual(try lock.seal(one).count, 720)
        }
        XCTAssertEqual(lock.open(try lock.seal(one))?.email, "", "An email that does not fit is left out, not the card")
    }

    func testTheWholeCrewHasTheSameShifts() throws {
        let mine = Shift.all(try paris(), now: evening), theirs = Shift.all(try paris("7001"), now: evening)
        XCTAssertEqual(mine.count, 2)
        XCTAssertEqual(mine.map(\.words), theirs.map(\.words))
        XCTAssertEqual(mine[0].others, ["7001", "7002", "7003", "7004"])
        XCTAssertEqual(theirs[0].others, ["4242", "7002", "7003", "7004"])
        // Someone who is not on it gets nothing, and a day after the duty it is over for everybody.
        XCTAssertEqual(Shift.all(try paris("9999"), now: evening), [])
        XCTAssertEqual(Shift.all(try paris(), now: mine[0].until), [])
    }

    @MainActor func testACardReachesTheCrew() async throws {
        let net = PretendCrew(), a = phone("a", net), b = phone("b", net), mine = try paris(), theirs = try paris("7001")
        a.keep(try card("4242", "0600000001"), shares: true)
        await a.sync(mine, now: evening, byHand: true)
        await b.sync(theirs, now: evening, byHand: true)
        XCTAssertEqual(b.card(of: sami, now: evening)?.phone.full, "+212600000001")
        XCTAssertNil(a.card(of: youssef, now: evening), "They share nothing")
        XCTAssertNil(a.card(of: sami, now: evening), "Your own card is no colleague's")
        // The service holds one box for each of the two flights, and neither the number nor the crew number is in them.
        let boxes = await net.all.map(\.box)
        XCTAssertEqual(boxes.count, 2)
        for box in boxes {
            let text = String(decoding: try XCTUnwrap(Data(base64Encoded: box)), as: UTF8.self)
            XCTAssertFalse(text.contains("600000001") || text.contains("4242"))
        }
        // It is on their phone without a connection, also after the app starts again, until a day after the duty.
        await net.down(true)
        let again = CrewBook(files: "test-b") { net.service }
        await again.sync(theirs, now: evening, byHand: true)
        XCTAssertTrue(again.card(of: sami, now: evening) != nil)
        let end = try XCTUnwrap(theirs.duties.first).end
        XCTAssertNotNil(again.card(of: sami, now: end.addingTimeInterval(86000)))
        XCTAssertNil(again.card(of: sami, now: end.addingTimeInterval(86500)))
    }

    @MainActor func testNotSharingAnyMore() async throws {
        let net = PretendCrew(), a = phone("a", net), b = phone("b", net), mine = try paris(), theirs = try paris("7001")
        let one = try card("4242", "0600000001")
        a.keep(one, shares: false)
        await a.sync(mine, now: evening, byHand: true)
        var left = await net.all.count
        XCTAssertEqual(left, 0, "Not shared, and sent all the same")
        a.keep(one, shares: true)
        await a.sync(mine, now: evening, byHand: true)
        await b.sync(theirs, now: evening, byHand: true)
        XCTAssertTrue(b.card(of: sami, now: evening) != nil)

        // Turned off without a connection: it waits, and goes through later.
        await net.down(true)
        a.keep(one, shares: false)
        await a.sync(mine, now: evening, byHand: true)
        XCTAssertTrue(a.waits)
        await net.down(false)
        await a.sync(mine, now: evening)
        XCTAssertFalse(a.waits)
        left = await net.all.count
        XCTAssertEqual(left, 0)
        await b.sync(theirs, now: evening, byHand: true)
        XCTAssertNil(b.card(of: sami, now: evening))
    }

    @MainActor func testSigningOutTakesTheCardBack() async throws {
        let net = PretendCrew(), a = phone("a", net), mine = try paris()
        a.keep(try card("4242", "0600000001"), shares: true)
        a.add(PhoneNumber("0600000003"), for: youssef)
        await a.sync(mine, now: evening, byHand: true)
        await net.down(true)
        a.clear()
        await a.sync(nil, now: evening)
        XCTAssertTrue(a.mine == nil && a.added.isEmpty)
        // The app was closed in between. The next start still knows what to take back.
        await net.down(false)
        let next = CrewBook(files: "test-a") { net.service }
        XCTAssertTrue(next.mine == nil && next.added.isEmpty)
        await next.sync(nil, now: evening)
        let left = await net.all.count
        XCTAssertEqual(left, 0)
    }

    @MainActor func testOnlyThePeopleOfTheDutyAndTheNewestCard() async throws {
        let net = PretendCrew(), a = phone("a", net), b = phone("b", net), c = phone("c", net), mine = try paris(), theirs = try paris("7001")
        // Someone who has the crew list, but is not on it.
        c.keep(try card("9999", "0600000009"), shares: true)
        await c.sync(theirs, now: evening, byHand: true)
        await a.sync(mine, now: evening, byHand: true)
        XCTAssertTrue(a.shared.isEmpty)
        // An iPhone and an iPad of one person.
        b.keep(try card("7001", "0600000002", made: 20), shares: true)
        c.keep(try card("7001", "0600000001", made: 10), shares: true)
        for book in [b, c] { await book.sync(theirs, now: evening, byHand: true) }
        await a.sync(mine, now: evening, byHand: true)
        XCTAssertEqual(a.shared.mapValues(\.card.phone.full), ["7001": "+212600000002"])
    }

    /// The app looks at the roster every minute. The service must not hear from it that often.
    @MainActor func testAsksTheServiceSeldom() async throws {
        let net = PretendCrew(), a = phone("a", net), mine = try paris()
        a.keep(try card("4242", "0600000001"), shares: true)
        for minute in 0..<14 { await a.sync(mine, now: evening.addingTimeInterval(Double(minute) * 60)) }
        var calls = await net.calls
        XCTAssertEqual(calls, 2, "One card left, one look")
        await a.sync(mine, now: evening.addingTimeInterval(16 * 60))
        calls = await net.calls
        XCTAssertEqual(calls, 3)
    }

    @MainActor func testNumbersAddedByHandNeedNoService() async throws {
        CrewBook(files: "test-d") { nil }.clear()
        let book = CrewBook(files: "test-d") { nil }
        XCTAssertFalse(book.hasNumber(youssef))
        book.add(PhoneNumber("0600000003"), for: youssef)
        await book.sync(try paris(), now: evening, byHand: true)
        let next = CrewBook(files: "test-d") { nil }
        XCTAssertTrue(next.hasNumber(youssef))
        XCTAssertEqual(next.added["7001"]?.full, "+212600000003")
        next.add(nil, for: youssef)
        XCTAssertFalse(CrewBook(files: "test-d") { nil }.hasNumber(youssef))
    }
}

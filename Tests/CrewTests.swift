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
        XCTAssertEqual(b.card(of: sami)?.phone?.full, "+212600000001")
        XCTAssertNil(a.card(of: youssef), "They share nothing")
        XCTAssertNil(a.card(of: sami), "Your own card is no colleague's")
        // The service holds one box for each of the two flights, and neither the number nor the crew number is in them.
        let boxes = await net.all.map(\.box)
        XCTAssertEqual(boxes.count, 2)
        for box in boxes {
            let text = String(decoding: try XCTUnwrap(Data(base64Encoded: box)), as: UTF8.self)
            XCTAssertFalse(text.contains("600000001") || text.contains("4242"))
        }
        // It is on their phone without a connection, also after the app starts again, and after it.
        await net.down(true)
        let again = CrewBook(files: "test-b") { net.service }
        await again.sync(theirs, now: evening, byHand: true)
        XCTAssertTrue(again.card(of: sami) != nil)
    }

    /// After the flight the number stays, for "Flying with". Before it, it goes with the duty.
    @MainActor func testNumbersStayAfterTheFlight() async throws {
        let net = PretendCrew(), a = phone("a", net), b = phone("b", net), mine = try paris(), theirs = try paris("7001")
        let after = try XCTUnwrap(theirs.duties.first).end.addingTimeInterval(3 * 86400)
        var empty = theirs
        empty.duties = []
        a.keep(try card("4242", "0600000001"), shares: true)
        await a.sync(mine, now: evening, byHand: true)
        await b.sync(theirs, now: evening, byHand: true)
        await b.sync(theirs, now: after, byHand: true)
        await b.sync(empty, now: after.addingTimeInterval(300 * 86400), byHand: true)
        XCTAssertEqual(CrewBook(files: "test-b") { net.service }.card(of: sami)?.phone?.full, "+212600000001")
        // As long as the flight itself.
        await b.sync(empty, now: after.addingTimeInterval(420 * 86400), byHand: true)
        XCTAssertNil(b.card(of: sami))

        // Taken off the duty before it: you never flew together.
        let c = phone("c", net)
        await c.sync(theirs, now: evening, byHand: true)
        XCTAssertNotNil(c.card(of: sami))
        await c.sync(empty, now: evening, byHand: true)
        XCTAssertNil(c.card(of: sami))
    }

    /// Flown together, and on a duty together again: no longer shared means gone.
    @MainActor func testAKeptNumberCanStillBeTakenBack() async throws {
        let net = PretendCrew(), a = phone("a", net), b = phone("b", net), once = try paris()
        // The same crew flies together again ten days later.
        func twice(_ roster: Roster) -> Roster {
            var both = roster, again = roster.duties[0]
            again.start += 10 * 86400
            again.end += 10 * 86400
            again.steps = again.steps.map { step in
                var step = step
                if !step.key.isEmpty { step.key += "-again" }
                return step
            }
            both.duties.append(again)
            return both
        }
        let mine = twice(once), theirs = twice(try paris("7001"))
        let between = try XCTUnwrap(once.duties.first).end.addingTimeInterval(2 * 86400)
        a.keep(try card("4242", "0600000001"), shares: true)
        await a.sync(mine, now: evening, byHand: true)
        await b.sync(theirs, now: evening, byHand: true)
        await b.sync(theirs, now: between, byHand: true)
        XCTAssertNotNil(b.card(of: sami))
        a.removeMine(now: between)
        await a.sync(mine, now: between, byHand: true)
        await b.sync(theirs, now: between, byHand: true)
        XCTAssertNil(b.card(of: sami))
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
        XCTAssertTrue(b.card(of: sami) != nil)

        // Turned off without a connection: it waits, and goes through later.
        await net.down(true)
        a.keep(one, shares: false)
        await a.sync(mine, now: evening, byHand: true)
        XCTAssertTrue(a.waits)
        await net.down(false)
        await a.sync(mine, now: evening)
        XCTAssertFalse(a.waits)
        // What lies there now says that it ended, for the other devices of this person. The number is gone.
        let cards = try await inside(net, mine)
        XCTAssertEqual(cards.count, 2)
        XCTAssertTrue(cards.allSatisfy { $0.phone == nil && $0.email.isEmpty })
        await b.sync(theirs, now: evening, byHand: true)
        XCTAssertNil(b.card(of: sami))
    }

    /// Everything that lies in the service for these shifts, opened.
    private func inside(_ net: PretendCrew, _ roster: Roster) async throws -> [ContactCard] {
        let locks = Shift.all(roster, now: evening).map { CrewLock(words: $0.words) }
        return await net.all.compactMap { left in locks.first { $0.slot == left.slot }?.open(left.box) }
    }

    /// An iPhone and an iPad of one person, and the phone of a colleague.
    @MainActor func testYourDevicesShareOneCard() async throws {
        let net = PretendCrew(), iPhone = phone("a", net), iPad = phone("b", net), colleague = phone("c", net)
        let mine = try paris(), theirs = try paris("7001")
        iPad.keep(try card("4242", "0600000001", made: 10), shares: true)
        await iPad.sync(mine, now: evening, byHand: true)

        // Found, so nobody is asked a second time. Without a connection the app does not know yet.
        await net.down(true)
        await iPhone.sync(mine, now: evening)
        XCTAssertFalse(iPhone.hasLooked)
        await net.down(false)
        await iPhone.sync(mine, now: evening)
        XCTAssertTrue(iPhone.hasLooked)
        XCTAssertEqual(iPhone.mine?.card, try card("4242", "0600000001", made: 10))
        XCTAssertEqual(iPhone.mine?.shares, true)

        // Changed on one, also if its clock runs behind.
        iPhone.keep(try card("4242", "0600000002", made: 5), shares: true)
        await iPhone.sync(mine, now: evening, byHand: true)
        await iPad.sync(mine, now: evening, byHand: true)
        XCTAssertEqual(iPad.mine?.card.phone?.full, "+212600000002")
        await colleague.sync(theirs, now: evening, byHand: true)
        XCTAssertEqual(colleague.card(of: sami)?.phone?.full, "+212600000002")

        // Turned off on one: off on both, and each keeps the number for later.
        iPad.keep(try card("4242", "0600000002", made: 20), shares: false)
        await iPad.sync(mine, now: evening, byHand: true)
        await colleague.sync(theirs, now: evening, byHand: true)
        XCTAssertNil(colleague.card(of: sami), "The other device still shares, but the newest word counts")
        await iPhone.sync(mine, now: evening, byHand: true)
        XCTAssertEqual(iPhone.mine?.shares, false)
        XCTAssertEqual(iPhone.mine?.card.phone?.full, "+212600000002")

        // On again, then deleted on the other one.
        iPhone.keep(try card("4242", "0600000002", made: 30), shares: true)
        await iPhone.sync(mine, now: evening, byHand: true)
        await iPad.sync(mine, now: evening, byHand: true)
        XCTAssertEqual(iPad.mine?.shares, true)
        iPad.removeMine(now: evening)
        XCTAssertNil(iPad.mine)
        await iPad.sync(mine, now: evening, byHand: true)
        await iPhone.sync(mine, now: evening, byHand: true)
        XCTAssertNil(iPhone.mine)
        await colleague.sync(theirs, now: evening, byHand: true)
        XCTAssertNil(colleague.card(of: sami))
        let left = try await inside(net, mine)
        XCTAssertTrue(left.allSatisfy { $0.phone == nil && $0.email.isEmpty })
        // It stays deleted, also after the app starts again.
        let next = CrewBook(files: "test-a") { net.service }
        await next.sync(mine, now: evening, byHand: true)
        XCTAssertTrue(next.mine == nil && next.own != nil)
    }

    /// Installed again: the secret of the cards left before is gone, so they stay there until the day after the duty.
    @MainActor func testInstalledAgain() async throws {
        let net = PretendCrew(), before = phone("a", net), after = phone("b", net), colleague = phone("c", net)
        let mine = try paris(), theirs = try paris("7001")
        before.keep(try card("4242", "0600000001"), shares: true)
        await before.sync(mine, now: evening, byHand: true)
        await after.sync(mine, now: evening)
        XCTAssertEqual(after.mine?.card.phone?.full, "+212600000001")
        after.removeMine(now: evening)
        await after.sync(mine, now: evening, byHand: true)
        await colleague.sync(theirs, now: evening, byHand: true)
        XCTAssertNil(colleague.card(of: sami), "The old card must not count any more")
    }

    /// A colleague who shares one flight with you could leave a card in your name there. Your devices do not take it.
    @MainActor func testACardInYourNameFromSomeoneElse() async throws {
        let net = PretendCrew(), mine = try paris(), shifts = Shift.all(mine, now: evening)
        func leave(_ owner: String, _ made: Int, under shifts: [Shift]) async throws {
            let one = try card("4242", "0600000009", made: made)
            try await net.service.keep(owner, shifts.map { shift in
                let lock = CrewLock(words: shift.words)
                return CrewService.Left(slot: lock.slot, until: Int.max, box: try lock.seal(one))
            })
        }
        XCTAssertEqual(shifts.count, 2)
        try await leave("x", 50, under: [shifts[0]])
        try await leave("y", Int(evening.timeIntervalSince1970) + 10 * 86400, under: shifts)
        let book = phone("a", net)
        await book.sync(mine, now: evening, byHand: true)
        XCTAssertTrue(book.hasLooked)
        XCTAssertNil(book.own)
    }

    /// Nobody to share with in the next month: there is nothing to look for, and the app may ask.
    @MainActor func testNoDutyWithOthers() async throws {
        let net = PretendCrew(), book = phone("a", net)
        var empty = try paris()
        empty.duties = []
        await book.sync(empty, now: evening)
        XCTAssertTrue(book.hasLooked && book.own == nil)
        let calls = await net.calls
        XCTAssertEqual(calls, 0)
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
        XCTAssertEqual(a.shared["7001"]?.card.phone?.full, "+212600000002")
        XCTAssertEqual(a.shared.count, 1)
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

import XCTest

/// Uses the app as its pilot would, on a made-up roster served by .github/portal.py.
class AppCase: XCTestCase {
    let app = XCUIApplication()
    let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    static let password = "good \"word' of\\pass&=+"
    var usual: [String] { ["-rosterURL", "http://localhost:8765/access/rs/crew/roster/v1", "-loginURL", "http://localhost:8766/", "-calm", "YES"] }
    let madeUpDay = ["-now", "2026-12-14T17:00:00Z", "-metar", "GMMN 141630Z 33012KT CAVOK 17/09 Q1024 NOSIG;LFPG 141630Z 24004KT 3000 BR BKN006 06/05 Q1021"]

    override func setUp() { continueAfterFailure = false }

    @discardableResult func portal(_ words: String) -> [String: Any] {
        var found: [String: Any] = [:]
        // The first call on a test Mac that just started can get lost, so it is made again.
        for _ in 0..<3 where found.isEmpty {
            let done = XCTestExpectation(description: "portal")
            URLSession.shared.dataTask(with: URLRequest(url: URL(string: "http://localhost:8765/control?\(words)")!, timeoutInterval: 20)) { data, _, _ in
                found = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                done.fulfill()
            }.resume()
            _ = XCTWaiter().wait(for: [done], timeout: 25)
        }
        XCTAssertFalse(found.isEmpty, "The made-up portal does not answer")
        return found
    }

    func anything(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }

    func see(_ words: String, _ seconds: TimeInterval = 12, line: UInt = #line) {
        if anything(words).waitForExistence(timeout: seconds) { return }
        picture("missing")
        XCTFail("“\(words)” is not on the screen", line: line)
    }

    func picture(_ name: String) {
        // iOS may ask late whether to save the password, over whatever the app shows.
        if phone.buttons["Not Now"].exists { phone.buttons["Not Now"].tap(); sleep(1) }
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// The colours down the middle of the screen, from top to bottom.
    func middleOfTheScreen() -> [[UInt8]] {
        let picture = XCUIScreen.main.screenshot().image.cgImage!, height = picture.height
        let paper = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paper.draw(picture, in: CGRect(x: -picture.width / 2, y: 0, width: picture.width, height: height))
        let bytes = paper.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<height).map { [bytes[$0 * 4], bytes[$0 * 4 + 1], bytes[$0 * 4 + 2]] }
    }

    /// Light or dark for the whole iPhone. The Mac does it: the switch of XCTest changes nothing on these iPhones.
    func theme(_ dark: Bool) {
        portal(dark ? "theme=dark" : "theme=light")
        sleep(4)
    }

    /// Whether most of the screen is dark.
    var isDark: Bool {
        let line = middleOfTheScreen()
        return line.filter { $0.allSatisfy { $0 < 90 } }.count > line.count / 2
    }

    /// Touches a field until the keyboard stays. On a very slow test Mac, iOS can take it away again after a few seconds.
    func focus(_ field: XCUIElement) {
        let keys = app.keyboards.firstMatch
        for _ in 0..<3 {
            field.tap()
            if keys.waitForExistence(timeout: 5) {
                sleep(1)
                if keys.exists { return }
            }
        }
    }

    func signIn(_ password: String, as name: String = "sami") {
        let user = app.textFields["Username"], secret = app.secureTextFields["Password"]
        XCTAssertTrue(user.waitForExistence(timeout: 30))
        if user.value as? String != name { focus(user); user.typeText(name) }
        // Both boxes and the button must stay clear of the keyboard.
        let keys = app.keyboards.firstMatch
        if keys.waitForExistence(timeout: 5) {
            sleep(1)
            XCTAssertLessThan(app.buttons["Get my roster"].frame.maxY, keys.frame.minY - 40, "The keyboard hides the button")
        }
        focus(secret)
        secret.typeText(password)
        // A slow test Mac can lose letters. The box shows a dot for each one that arrived.
        for _ in 0..<3 where (secret.value as? String ?? "").count != password.count {
            sleep(2)
            secret.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
            secret.typeText(password)
        }
        secret.typeText("\n")
    }

    func allow(_ button: String, line: UInt = #line) {
        let button = phone.buttons[button]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "iOS did not ask", line: line)
        button.tap()
    }

    /// iOS asks about notifications once for an installed app, so only the first test of a run sees the question.
    private static var hasAsked = false

    /// Live watch is offered once, after the first sign-in. iOS asks about notifications after the choice, not before.
    func answerTheOffer(_ choice: String = "Not now", picture name: String? = nil) {
        notNow()
        XCTAssertTrue(app.buttons[choice].waitForExistence(timeout: 30), "Live watch was not offered")
        see("Jeppesen does not tell apps when a roster changes")
        sleep(1)
        if let name { picture(name) }
        app.buttons[choice].tap()
        // iOS may lay "Save Password?" over the page. The first touch then only closes that. The next page has a "Not now" too,
        // so a second touch is only for this one.
        for _ in 0..<3 {
            if phone.buttons["Allow"].waitForExistence(timeout: Self.hasAsked ? 3 : 6) { break }
            guard anything("Jeppesen does not tell apps").exists, app.buttons[choice].exists else { break }
            app.buttons[choice].tap()
        }
        if !Self.hasAsked || phone.buttons["Allow"].exists { allow("Allow") }
        Self.hasAsked = true
    }

    /// iOS may offer to save the password, seconds after the sign-in and over any page.
    func notNow() {
        // iOS draws it inside the app's window, other questions in its own.
        let places = [app.buttons["Not Now"].firstMatch, phone.buttons["Not Now"].firstMatch]
        let end = Date().addingTimeInterval(3)
        while !places.contains(where: \.exists), Date() < end { usleep(200_000) }
        guard let question = places.first(where: \.exists) else { return }
        question.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "The question about the password does not close")
    }

    func tab(_ name: String) { (app.tabBars.buttons[name].exists ? app.tabBars.buttons[name] : app.buttons[name].firstMatch).tap() }

    func flip(_ name: String) {
        let toggle = app.switches[name].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        (toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle).tap()
    }

    func start(_ more: [String]) {
        app.launchArguments = usual + more + ["-fresh", "YES"]
        app.launch()
        signIn(Self.password)
        answerTheOffer()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
    }

    func close() { app.buttons["Close"].firstMatch.tap(); sleep(1) }
}

final class UsingTheAppTests: AppCase {
    func testADayWithTheApp() {
        portal("reset")
        app.launchArguments = usual + madeUpDay + ["-fresh", "YES"]
        app.launch()

        // A wrong password first: said clearly, and sent once.
        signIn("wrong")
        see("RAM refused this login")
        see("Incorrect user ID or password")
        picture("01 sign in refused")
        XCTAssertEqual(portal("mode=ok")["tries"] as? Int, 1)
        signIn(Self.password)
        answerTheOffer(picture: "01b live watch offer")

        let pass = app.buttons["boarding pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 20))
        // The aircraft is the registration, not the type.
        for words in ["Tomorrow, AT 760", "in 14 h", "Casablanca", "CNROA", "Day off"] { see(words) }
        // The numbers of the month stand between the red card and the roster.
        let hours = anything("40:46").frame, first = anything("Day off").frame
        XCTAssertGreaterThan(hours.minY, pass.frame.maxY, "The month is not under the red card")
        XCTAssertLessThan(hours.maxY, first.minY, "The month is not above the roster")
        sleep(1)
        picture("02 roster")
        // The arrow turns into a check mark, then comes back. iOS's own question would take the touch.
        notNow()
        app.buttons["Refresh"].tap()
        let done = app.buttons.matching(NSPredicate(format: "value == 'Up to date'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "No check mark after a refresh")
        picture("02b check mark")
        XCTAssertTrue(done.waitForNonExistence(timeout: 6), "The check mark stays")
        app.swipeUp()
        sleep(1)
        see("OFF")
        picture("03 roster lower")
        app.swipeUp()
        app.swipeUp()
        see("40:46")
        see("Updated")
        sleep(1)
        picture("04 roster end")

        // Hours, with a limit typed in.
        app.buttons["Hours and limits"].tap()
        see("17:25")
        let limit = app.textFields["Per 28 days"]
        limit.tap()
        limit.typeText("100")
        see("82:35 left")
        picture("05 hours")
        close()
        app.buttons["Flying with"].tap()
        // One button for each position.
        see("Youssef Alami")
        XCTAssertFalse(anything("Nadia Bennis").exists)
        picture("06a flying with, captains")
        app.buttons["CA"].tap()
        see("Karim Tazi")
        XCTAssertFalse(anything("Youssef Alami").exists)
        picture("06b flying with, cabin crew")
        app.textFields["Name of a colleague"].tap()
        app.textFields["Name of a colleague"].typeText("ala")
        see("Youssef Alami")
        see("4 flights so far")
        XCTAssertFalse(anything("Omar Idrissi").exists)
        picture("06 flying with")
        close()

        // The duty and what opens from it.
        for _ in 0..<4 where !pass.isHittable { app.swipeDown() }
        pass.tap()
        see("AT 760 to CDG")
        see("Clear, wind 330 at 12 kt")
        see("Mist, visibility 3,000 m")
        sleep(1)
        picture("07 duty")
        app.swipeUp()
        sleep(1)
        see("Youssef Alami, Matricule 7001")
        see("FO")
        see("Instructor")
        see("Trainee")
        picture("08 duty lower")
        app.swipeDown()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake up'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["wake time"].waitForExistence(timeout: 10))
        see("Your phone's time")
        let before = app.staticTexts["wake time"].label
        see("Arrive at airport")
        for name in ["Drive to airport", "At airport before report"] {
            app.buttons["More, \(name)"].tap()
            sleep(1)
            XCTAssertNotEqual(app.staticTexts["wake time"].label, before, name)
            app.buttons["Less, \(name)"].tap()
            sleep(1)
            XCTAssertEqual(app.staticTexts["wake time"].label, before, name)
        }
        app.switches["Remind me"].firstMatch.tap()
        sleep(1)
        picture("09 wake up")
        close()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Family'")).firstMatch.tap()
        see("Flying to Paris on Tuesday 15 at 08:00. One night there. Back in Casablanca on Wednesday 16 at 11:10.")
        sleep(1)
        picture("10 family")
        close()
        close()

        app.tabBars.buttons["Calendar"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sunday 20'")).firstMatch.tap()
        see("AT 832")
        sleep(1)
        picture("11 calendar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Share with family'")).firstMatch.tap()
        see("Make the link")
        sleep(1)
        picture("12 family link")
        close()
        app.tabBars.buttons["Settings"].tap()
        see("Live watch")
        sleep(1)
        picture("13 settings")
        app.swipeUp()
        app.buttons["Dark"].tap()
        sleep(1)
        picture("14 settings dark")
        app.tabBars.buttons["Roster"].tap()
        sleep(1)
        picture("15 roster dark")
        XCTAssertTrue(isDark, "The dark look does not come on")
        // A day in the middle of a trip that goes on after Sunday.
        app.tabBars.buttons["Calendar"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sunday 27'")).firstMatch.tap()
        see("Layover DSS")
        sleep(1)
        picture("15b calendar dark")
        app.tabBars.buttons["Roster"].tap()
        pass.tap()
        sleep(2)
        picture("16 duty dark")
    }

    /// Who is with you on a reserve and in the simulator.
    func testThePeopleOfAReserveAndASimulator() {
        portal("reset")
        start(madeUpDay)
        func open(_ duty: String) {
            let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", duty)).firstMatch
            for _ in 0..<5 where !line.isHittable { app.swipeUp() }
            line.tap()
            sleep(2)
        }
        open("Reserve 3")
        for words in ["On reserve with you", "Omar Idrissi", "Hicham Sefrioui", "FO", "Sara Kettani"] { see(words) }
        picture("29 reserve")
        // The flights it could be called for: the 737 only, with the pilots only.
        for words in ["Possible flights", "For you: 737, FO", "CMN → CDG", "FO Berrada Adam", "No FO listed", "CMN → GVA", "No crew shown yet"] { see(words, 30) }
        for words in ["CMN → JFK", "CMN → MXP", "CMN → ORY", "15:46"] { XCTAssertFalse(anything(words).exists, words) }
        let flight = app.buttons.matching(NSPredicate(format: "label CONTAINS 'CMN → CDG' AND label CONTAINS 'AT 780'")).firstMatch
        for _ in 0..<4 where !flight.isHittable { app.swipeUp(velocity: .slow) }
        flight.tap()
        see("Chraibi Salma")
        XCTAssertFalse(anything("Bennis Nadia").exists, "A pilot does not see the cabin crew here")
        sleep(1)
        picture("29b reserve, flight open")
        XCTAssertFalse(anything("maybe training").exists)
        for _ in 0..<4 where !app.buttons["Without FO"].isHittable { app.swipeDown(velocity: .slow) }
        app.buttons["Without FO"].tap()
        see("CMN → RAK")
        for words in ["CMN → MAD", "CMN → GVA"] { XCTAssertFalse(anything(words).exists, words) }
        sleep(1)
        picture("29c reserve, without FO")
        app.buttons["All"].tap()
        let refresh = app.buttons["Refresh flights"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 20))
        for _ in 0..<4 where !refresh.isHittable { app.swipeDown(velocity: .slow) }
        let before = portal("mode=ok")["reports"] as? Int ?? 0
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'AT 780'")).firstMatch, place = first.frame.minY
        refresh.tap()
        // While the arrow turns, then with the check mark, then at rest: the flights below stay where they are.
        for n in 1...4 {
            XCTAssertEqual(first.frame.minY, place, accuracy: 0.5, "The flights moved")
            if n == 1 { picture("29e reserve, refreshing") }
            sleep(1)
        }
        XCTAssertEqual(portal("mode=ok")["reports"] as? Int, before + 5, "One timetable and four crews")
        let friend = anything("Hicham Sefrioui"), title = app.staticTexts["Possible flights"]
        XCTAssertLessThan(friend.frame.minY, title.frame.minY, "The people on reserve come first")

        // Closed and opened again without an answer from RAM: the last results are still there.
        portal("mode=down")
        app.terminate()
        app.launchArguments = usual + madeUpDay
        app.launch()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
        open("Reserve 3")
        for words in ["FO Berrada Adam", "No FO listed", "RAM's site is not available right now"] { see(words, 20) }
        picture("29d reserve, opened again")
        portal("mode=ok")
        close()
        open("Simulator")
        for words in ["Reda Lahlou", "Examiner", "Youssef Alami", "CDB"] { see(words) }
        picture("30 simulator")
    }

    /// Your own card after signing in, then the crew with and without a number. The colleagues and their numbers are made up.
    func testTheNumbersOfTheCrew() {
        portal("reset")
        app.launchArguments = usual + madeUpDay + ["-pretendCrew", "YES", "-pretendCards", "7001=+212600000002,7004=+212600000004", "-fresh", "YES"]
        app.launch()
        signIn(Self.password, as: "sami@example.com")
        answerTheOffer()

        // Name and email come from RAM and cannot be typed in.
        see("Your contact card", 30)
        for words in ["Sami Testeur", "sami@example.com", "Only people on the same duty as you"] { see(words) }
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "value CONTAINS 'Sami' OR value CONTAINS 'example.com'")).count, 0)
        let phone = app.textFields["Phone"]
        for _ in 0..<5 where !phone.isHittable { notNow() }
        focus(phone)
        phone.typeText("06000")
        press("Save my card")
        see("This number is not complete")
        focus(phone)
        phone.typeText("00001")
        app.swipeUp(velocity: .slow)
        sleep(1)
        picture("70 your card")
        press("Save my card")

        let pass = app.buttons["boarding pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 20))
        sleep(1)
        pass.tap()
        see("AT 760 to CDG")
        app.swipeUp()
        see("A red phone means you can reach this person")
        picture("71 crew with numbers")
        person("Youssef Alami")
        for words in ["+212 6 00 00 00 02", "crew7001@example.com", "WhatsApp", "Tue 15, CDG", "4 flights"] { see(words) }
        picture("72 colleague with a number")
        close()

        person("Karim Tazi")
        see("No number yet")
        see("Karim Tazi is not sharing a number in Roster")
        picture("73 colleague without a number")
        app.buttons["Add the number myself"].tap()
        let typed = app.textFields["Phone number"]
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        // The keyboard comes by itself. A very slow test Mac can lose it again, then the field is touched.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { focus(typed) }
        typed.typeText("0600000003")
        press("Save the number")
        see("+212 6 00 00 00 03")
        see("Added by you")
        picture("74 number added by hand")
        close()
        close()

        app.tabBars.buttons["Settings"].tap()
        see("+212 6 00 00 00 01, shared with your crew")
        picture("75 settings with the card")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your contact card'")).firstMatch.tap()
        press("Delete my card")
        see("Your crew stops seeing your number")
        sleep(1)
        picture("76 delete the card")
        app.buttons.matching(identifier: "Delete my card").allElementsBoundByIndex.last?.tap()
        see("Add your phone number, so your crew can reach you")
    }

    /// The card was filled in on another device of the same person. The app finds it and does not ask again.
    func testTheCardOfYourOtherDevice() {
        portal("reset")
        app.launchArguments = usual + madeUpDay + ["-pretendCrew", "YES", "-pretendCards", "4242=+212600000001", "-fresh", "YES"]
        app.launch()
        signIn(Self.password, as: "sami@example.com")
        answerTheOffer()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
        // The next page would come after a second.
        for _ in 0..<5 {
            sleep(2)
            XCTAssertFalse(anything("So the crew on your duties can reach you").exists, "Asked for a card that is already there")
        }
        notNow()
        app.tabBars.buttons["Settings"].tap()
        see("+212 6 00 00 00 01, shared with your crew")
        picture("77 card of the other device")
    }

    private func person(_ name: String) {
        let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        for _ in 0..<3 where !line.isHittable { app.swipeUp() }
        line.tap()
        sleep(1)
    }

    /// The number keyboard can lie over a button. Scrolling closes it, as a person would do.
    private func press(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No button “\(name)”")
        for _ in 0..<3 where !button.isHittable || app.keyboards.firstMatch.exists && button.frame.maxY > app.keyboards.firstMatch.frame.minY {
            app.swipeUp(velocity: .slow)
            sleep(1)
        }
        button.tap()
    }

    /// The red of the top showed again in the middle of the screen when a duty had little to say.
    func testNoRedUnderAShortDuty() {
        portal("reset")
        portal("version=short")
        start(madeUpDay)
        app.buttons["boarding pass"].tap()
        see("Send times")
        sleep(2)
        picture("31 short duty")
        XCTAssertFalse(redInTheMiddle(from: 0.4), "Red shows below the last card")
    }

    /// Looks for the red of the page down the middle of the screen, from this part of its height to the bottom.
    private func redInTheMiddle(from part: Double) -> Bool {
        let line = middleOfTheScreen()
        return line[Int(Double(line.count) * part)...].contains { $0[0] > 160 && $0[1] < 70 && $0[2] < 100 }
    }

    /// The red card moves by itself: the plane takes off, then the light and the dots go on.
    func testTheRedCardIsAlive() {
        portal("reset")
        start(madeUpDay)
        app.terminate()
        app.launchArguments = usual.dropLast(2) + madeUpDay
        app.launch()
        let pass = app.buttons["boarding pass"]
        XCTAssertTrue(pass.waitForExistence(timeout: 20))
        var looks: [Data] = []
        for n in 1...5 {
            looks.append(pass.screenshot().pngRepresentation)
            picture("27 red card \(n)")
            usleep(400_000)
        }
        XCTAssertEqual(Set(looks).count, 5, "The red card stands still")
        theme(true)
        for _ in 0..<10 where !isDark { sleep(1) }
        picture("27b red card, dark")
        XCTAssertTrue(isDark, "The app does not follow the dark theme")
        theme(false)
        pass.tap()
        picture("28 duty opening")
        see("AT 760 to CDG")
    }

    /// A flight of today, by the real clock, as Apple's Calendar shows it.
    func testDetailsInTheIPhoneCalendar() {
        portal("reset")
        portal("version=soon")
        start([])
        tab("Calendar")
        for _ in 0..<3 where !app.switches["Add to iPhone Calendar"].firstMatch.isHittable { app.swipeUp() }
        flip("Add to iPhone Calendar")
        // Apple's calendar service can take more than a minute to wake up on a test Mac, and iOS asks only then.
        let allow = phone.buttons["Allow Full Access"], added = app.switches["Add to iPhone Calendar"].firstMatch
        for _ in 0..<150 where !allow.exists && added.value as? String != "1" { sleep(1) }
        if allow.exists { allow.tap() }
        for _ in 0..<60 where added.value as? String != "1" { sleep(1) }
        XCTAssertEqual(added.value as? String, "1", "The switch did not turn on")
        sleep(3)
        picture("24 added to the iPhone calendar")
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        // Its questions come one after the other, and not always at once.
        for _ in 0..<2 {
            for name in ["Continue", "Not Now", "Don’t Allow"] {
                for place in [calendar, phone] where place.buttons[name].waitForExistence(timeout: 2) { place.buttons[name].tap() }
            }
        }
        // The flight leaves in a little over two hours. Late in the evening that is tomorrow's page.
        let leaves = Date().addingTimeInterval(125 * 60)
        if !Calendar.current.isDateInToday(leaves) { XCUIDevice.shared.system.open(URL(string: "calshow:\(Int(leaves.timeIntervalSinceReferenceDate))")!) }
        sleep(1)
        picture("25 iPhone calendar")
        let entry = calendar.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'AT760'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "The flight is not in the iPhone calendar")
        // Tomorrow's page opens in the morning, with a flight of the night above it, under the bar.
        for _ in 0..<4 where !entry.isHittable { calendar.swipeDown(velocity: .slow) }
        entry.tap()
        let crew = NSPredicate(format: "label CONTAINS 'YOUSSEF ALAMI' OR value CONTAINS 'YOUSSEF ALAMI'")
        XCTAssertTrue(calendar.descendants(matching: .any).matching(crew).firstMatch.waitForExistence(timeout: 10), "The crew is not in the entry")
        picture("26 flight in the iPhone calendar")
    }

    /// The roster is there as soon as the face is recognised, at the start and on the way back.
    func testFaceIDIsQuick() {
        portal("reset")
        start(madeUpDay)
        portal("face=enroll")
        app.terminate()
        app.launchArguments = usual + madeUpDay + ["-faceID", "YES"]
        app.launch()
        // iOS asks once whether the app may use Face ID.
        for name in ["OK", "Allow"] where phone.buttons[name].waitForExistence(timeout: 5) { phone.buttons[name].tap(); break }
        let pass = app.buttons["boarding pass"]
        for round in ["start", "way back"] {
            sleep(3)
            XCTAssertFalse(pass.exists && pass.isHittable, "The roster shows before the face is known")
            picture("32 locked, \(round)")
            portal("face=match")
            let known = Date()
            while !(pass.exists && pass.isHittable), Date().timeIntervalSince(known) < 8 { usleep(100_000) }
            XCTAssertTrue(pass.isHittable, "Still locked after the face was recognised")
            XCTAssertLessThan(Date().timeIntervalSince(known), 5, "Opening took too long")
            sleep(1)
            picture("33 open, \(round)")
            XCUIDevice.shared.press(.home)
            sleep(3)
            app.activate()
        }
    }

    func testWithoutConnectionThenAChange() {
        portal("reset")
        app.launchArguments = usual + madeUpDay + ["-fresh", "YES"]
        app.launch()
        signIn(Self.password)
        answerTheOffer()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))

        // RAM out of reach: closed and opened again, the roster is still there.
        portal("mode=down")
        app.terminate()
        app.launchArguments = usual + madeUpDay
        app.launch()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
        sleep(3)
        XCTAssertFalse(app.buttons["Turn on Live watch"].exists, "Offered once is enough")
        app.buttons["Refresh"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "value == 'Not refreshed'")).firstMatch.waitForExistence(timeout: 10), "No X after a refresh that failed")
        see("RAM's site is down")
        XCTAssertTrue(app.buttons["boarding pass"].exists)
        picture("20 offline")
        portal("mode=empty")
        app.buttons["Refresh"].tap()
        see("RAM sent an empty roster")
        XCTAssertTrue(app.buttons["boarding pass"].exists)

        // RAM moves a flight: the app says so by itself.
        portal("mode=ok&version=changed")
        app.buttons["Refresh"].tap()
        XCTAssertTrue(app.buttons["news"].waitForExistence(timeout: 20))
        see("2 roster changes")
        XCTAssertFalse(anything("empty roster").exists)
        sleep(1)
        picture("21 change")
        sleep(6)
        app.buttons["news"].tap()
        see("AT 832 moved")
        sleep(1)
        picture("22 what changed")
        close()
        XCTAssertFalse(app.buttons["news"].exists, "Read changes leave the main page")
        app.swipeUp()
        see("Moved")
        picture("23 marked in the month")

        // RAM brings out the next month: one piece of news.
        portal("version=january")
        for _ in 0..<4 where !app.buttons["Refresh"].isHittable { app.swipeDown() }
        app.buttons["Refresh"].tap()
        see("January roster is out", 20)
        see("6 duties, the first on Sat 2 Jan")
        for _ in 0..<3 { app.swipeDown() }
        sleep(1)
        picture("24 new month")
    }

    func testAnExtraStepOnRamsPage() {
        portal("reset")
        portal("mode=code")
        app.launchArguments = usual + madeUpDay + ["-fresh", "YES"]
        app.launch()
        signIn(Self.password)
        see("RAM asks for one more step")
        XCTAssertEqual(portal("mode=code")["tries"] as? Int, 1)
        app.buttons["Continue on RAM's page"].tap()
        let web = app.webViews.firstMatch
        // The first web page on a test Mac takes its time.
        if !web.textFields.firstMatch.waitForExistence(timeout: 90) {
            picture("RAM's page")
            XCTFail("RAM's page did not open")
        }
        web.textFields.firstMatch.tap()
        // Like RAM's own page, this one takes only an email address.
        web.textFields.firstMatch.typeText("sami@example.com")
        web.secureTextFields.firstMatch.tap()
        web.secureTextFields.firstMatch.typeText(Self.password + "\n")
        notNow()
        XCTAssertTrue(web.buttons["OK"].waitForExistence(timeout: 20))
        web.textFields.firstMatch.tap()
        web.textFields.firstMatch.typeText("123\n")
        answerTheOffer()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 30))
    }
}

/// The part that matters most: the app is closed, the roster changes, and the phone says so.
final class LiveWatchTests: AppCase {
    func testAChangeReachesAClosedApp() {
        portal("reset")
        app.launchArguments = usual + madeUpDay + ["-fresh", "YES"]
        app.launch()
        signIn(Self.password)
        answerTheOffer("Turn on Live watch")
        allow("Allow While Using App")
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(anything("What Live watch is for").exists, "The details stay closed until asked for")
        for _ in 0..<3 where !app.buttons["Show more details"].isHittable { app.swipeUp() }
        app.buttons["Show more details"].tap()
        see("What Live watch is for")
        sleep(1)
        picture("29 live watch details")
        app.buttons["Show less"].tap()
        see("Watching")
        // Off and on again from Settings.
        flip("Live watch")
        XCTAssertTrue(anything("Watching").waitForNonExistence(timeout: 10))
        flip("Live watch")
        see("Watching")
        app.buttons["2 min"].tap()
        see("Watching")
        sleep(1)
        picture("30 live watch")

        XCUIDevice.shared.press(.home)
        sleep(20)
        XCTAssertTrue(phone.icons["Roster"].firstMatch.isHittable, "The Home Screen is not in front")
        // Xcode may still call an app that uses the location "in front". Asleep or stopped would be wrong.
        XCTAssertFalse([.notRunning, .runningBackgroundSuspended].contains(app.state), "Live watch must keep the closed app awake")
        portal("version=changed")
        let start = Date()
        let alert = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '2 roster changes'")).firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 170), "No alert reached the phone")
        picture("31 alert on the phone after \(Int(Date().timeIntervalSince(start))) s")
    }

    func testCountdownOnTheLockScreen() {
        // A report time a little over an hour away, by the real clock.
        portal("reset")
        portal("version=soon")
        app.launchArguments = usual + ["-fresh", "YES"]
        app.launch()
        signIn(Self.password)
        answerTheOffer()
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 20))
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(3)
        picture("40 dynamic island")
        let countdown = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Report in'")).firstMatch
        // A slow test Mac can lose the touch of the lock button. The Home Screen is then still there.
        for _ in 0..<3 where !countdown.exists {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            sleep(3)
            XCUIDevice.shared.press(.home)
            if countdown.waitForExistence(timeout: 10) { break }
        }
        sleep(1)
        picture("41 lock screen")
        XCTAssertTrue(countdown.exists, "No countdown on the Lock Screen")
    }
}

/// iPad: the list on the left, the chosen duty on the right.
final class PadTests: AppCase {
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func testTheListAndTheDutySideBySide() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        portal("reset")
        start(madeUpDay)
        // The next duty is open from the start, and nothing covers the list.
        see("AT 760 to CDG")
        XCTAssertFalse(app.buttons["Close"].exists)
        // Placed like Ma Paie: logo, month in the middle and refresh in one row at the top, the menu at the bottom.
        let screen = app.windows.firstMatch.frame, month = app.staticTexts["December 2026"].firstMatch.frame, refresh = app.buttons["Refresh"].firstMatch.frame, menu = app.buttons["Calendar"].firstMatch.frame
        sleep(1)
        picture("50 iPad")
        XCTAssertEqual(month.midX, screen.midX, accuracy: 12, "The month is not in the middle")
        XCTAssertGreaterThan(refresh.maxX, screen.maxX - 24, "Refresh is not on the right")
        XCTAssertEqual(month.midY, refresh.midY, accuracy: 4)
        XCTAssertGreaterThan(menu.minY, screen.maxY - 110, "The menu is not at the bottom")
        // The route is drawn once, on the red card. The duty next to it only names it.
        see("CMN → CDG → CMN, 2 flights")
        let brussels = app.buttons.matching(NSPredicate(format: "label CONTAINS 'CMN → BRU'")).firstMatch
        for _ in 0..<4 where !brussels.isHittable { app.scrollViews.firstMatch.swipeUp() }
        brussels.tap()
        see("AT 832 to BRU")
        XCTAssertTrue(app.buttons["boarding pass"].exists, "The list went away")
        XCTAssertFalse(anything("AT 760 to CDG").exists)
        sleep(1)
        picture("51 iPad other duty")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Family'")).firstMatch.tap()
        see("Flying to Brussels")
        sleep(1)
        picture("52 iPad family")
        close()
        tab("Calendar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Saturday 26'")).firstMatch.tap()
        see("AT 501 to DSS")
        sleep(1)
        picture("53 iPad calendar")
        tab("Settings")
        see("Live watch")
        sleep(1)
        picture("54 iPad settings")
        app.swipeUp()
        app.buttons["Dark"].tap()
        tab("Roster")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        see("AT 501 to DSS")
        picture("55 iPad upright, dark")
        XCTAssertTrue(isDark, "The dark look does not come on")
    }

    /// Scrolls the list on the left until a line is clear of the bar and the menu, then touches it.
    private func touch(_ words: String) {
        let line = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch, list = app.scrollViews.firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), words)
        // The window, not the app: after a turn the app still gives its old size.
        let screen = app.windows.firstMatch.frame
        for _ in 0..<8 where line.frame.minY < 110 || line.frame.maxY > screen.maxY - 110 {
            if line.frame.midY > screen.midY { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
        }
        XCTAssertLessThan(line.frame.maxY, screen.maxY - 60, "“\(words)” is not on the screen")
        line.tap()
    }

    /// Looking from one duty to the next, turning the iPad each time: the right side always shows the duty touched last.
    func testQuickTouchesAndTurning() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        portal("reset")
        start(madeUpDay)
        for (n, turn) in [UIDeviceOrientation.portrait, .landscapeRight, .portrait, .landscapeLeft].enumerated() {
            XCUIDevice.shared.orientation = turn
            let window = app.windows.firstMatch
            for _ in 0..<20 where (window.frame.height > window.frame.width) != turn.isPortrait { sleep(1) }
            XCTAssertEqual(window.frame.height > window.frame.width, turn.isPortrait, "The app did not turn")
            sleep(2)
            for (line, step) in [("CMN → BRU", "AT 832 to BRU"), ("CMN → LIS", "AT 982 to LIS"), ("CMN → CDG", "AT 760 to CDG")] {
                touch(line)
                see(step, 4)
            }
            let screen = app.windows.firstMatch.frame
            XCTAssertEqual(app.staticTexts["December 2026"].firstMatch.frame.midX, screen.midX, accuracy: 12, "The month is not in the middle")
            XCTAssertGreaterThan(app.buttons["Refresh"].firstMatch.frame.maxX, screen.maxX - 24, "Refresh is not on the right")
            if n < 2 { picture("56 iPad turned \(n + 1)") }
        }
        // A question opens next to its button, and touching anywhere else closes it.
        tab("Settings")
        see("Your login stays on this iPad")
        let button = app.buttons["Sign out"].firstMatch, place = button.frame
        button.tap()
        see("are removed from this iPad")
        sleep(1)
        picture("57 iPad sign out")
        XCTAssertLessThan(abs(anything("are removed from this iPad").frame.midY - place.midY), 260, "The question is far from its button")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7)).tap()
        sleep(1)
        XCTAssertFalse(anything("are removed from this iPad").exists)
        tab("Roster")
        XCTAssertTrue(app.buttons["boarding pass"].waitForExistence(timeout: 5))
    }

    /// A narrow window has one side, like an iPhone. iPadOS keeps the size, so this must stay the last test of the class: they run by name.
    func testUsingANarrowWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on an iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        portal("reset")
        start(madeUpDay)
        // iPadOS shows a small handle in the corner. It has to be caught exactly.
        for inset in [5.0, 5, 10, 14] where app.windows.firstMatch.frame.width > 700 {
            let corner = app.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -inset, dy: -inset))
            corner.press(forDuration: 0.4, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(3)
        }
        picture("58 iPad narrow window")
        try XCTSkipIf(app.windows.firstMatch.frame.width > 700, "iPadOS did not make the window smaller")
        XCTAssertTrue(app.buttons["boarding pass"].exists)
        XCTAssertTrue(app.staticTexts["December 2026"].exists, "VoiceOver no longer says the whole month")
        XCTAssertFalse(anything("AT 760 to CDG").exists, "Two sides in a narrow window")
        app.buttons["boarding pass"].tap()
        see("AT 760 to CDG")
        sleep(1)
        picture("59 iPad narrow window, duty")
        close()
    }
}

/// Puts the widget on the Home Screen by hand, then makes the Home Screen clear, where iOS draws its Liquid Glass.
final class WidgetTests: AppCase {
    private func step(_ element: XCUIElement, _ what: String, _ seconds: TimeInterval = 10) {
        if !element.waitForExistence(timeout: seconds) {
            picture("widget stopped at \(what)")
            let tree = XCTAttachment(string: phone.debugDescription)
            (tree.name, tree.lifetime) = ("home screen at \(what)", .keepAlways)
            add(tree)
            XCTFail("No \(what)")
        }
        element.tap()
        sleep(2)
    }

    private func editHomeScreen() {
        if phone.buttons["Edit"].exists { return }
        phone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 2)
        sleep(1)
    }

    /// Default, Dark, Clear or Tinted; then Light, Dark or Auto for the last two. iOS draws the widgets again, which takes a while.
    private func homeScreen(_ style: String, _ shade: String? = nil) {
        editHomeScreen()
        step(phone.buttons["Edit"], "Edit button for \(style)")
        step(phone.buttons["Customize"], "Customize")
        step(phone.buttons[style].firstMatch, style)
        if let shade {
            let all = phone.buttons.matching(NSPredicate(format: "label == %@", shade))
            step(all.element(boundBy: max(0, all.count - 1)), "\(style) \(shade)")
        }
        XCUIDevice.shared.press(.home)
        sleep(20)
    }

    /// How many points of the wide widget are letters: dark ones on white, or white ones on black and on glass.
    private func letters(white: Bool) -> Int {
        let picture = XCUIScreen.main.screenshot().image.cgImage!, width = picture.width, height = picture.height
        let paper = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paper.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = paper.data!.assumingMemoryBound(to: UInt8.self)
        var found = 0
        for y in height * 35 / 100 ..< height * 51 / 100 {
            for x in width / 10 ..< width * 9 / 10 {
                let one = bytes + (y * width + x) * 4
                if (0..<3).allSatisfy({ white ? one[$0] > 225 : one[$0] < 60 }) { found += 1 }
            }
        }
        return found
    }

    /// The picture, once iOS has drawn the widgets. A widget that stays empty is a failure.
    private func widgets(_ name: String, white: Bool) {
        let start = Date()
        while letters(white: white) < 1500, Date().timeIntervalSince(start) < 90 { sleep(3) }
        sleep(2)
        picture(name)
        XCTAssertGreaterThan(letters(white: white), 1500, "\(name): the wide widget is empty")
    }

    func testOnTheHomeScreen() {
        portal("reset")
        portal("version=soon")
        start([])
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(2)
        picture("70 icon on the home screen")
        // The gallery shows the small one, the wide one, then the ring.
        for page in 0..<3 {
            editHomeScreen()
            step(phone.buttons["Edit"], "Edit button")
            step(phone.buttons["Add Widget"], "Add Widget")
            let search = phone.searchFields.firstMatch
            step(search, "search field")
            search.typeText("Roster")
            sleep(2)
            step(phone.descendants(matching: .any).matching(NSPredicate(format: "label == 'Roster' AND (elementType == %d OR elementType == %d)", XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.button.rawValue)).firstMatch, "Roster in the gallery")
            for _ in 0..<page {
                phone.swipeLeft()
                sleep(1)
            }
            picture("72 choosing widget \(page + 1)")
            step(phone.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch, "Add Widget in the gallery")
        }
        phone.buttons["Done"].firstMatch.tap()
        sleep(2)
        widgets("73 widgets, light", white: false)
        theme(true)
        sleep(6)
        picture("73b widgets, dark theme")
        homeScreen("Dark")
        widgets("73c widgets, dark icons", white: true)
        homeScreen("Clear", "Dark")
        widgets("74 widgets, clear and dark", white: true)
        theme(false)
        homeScreen("Clear", "Light")
        picture("75 widgets, clear and light")
    }
}

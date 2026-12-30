import XCTest

/// Uses the app as its pilot would, on a made-up roster served by .github/portal.py.
class AppCase: XCTestCase {
    let app = XCUIApplication()
    let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    static let password = "good \"word' of\\pass&=+"
    var usual: [String] { ["-rosterURL", "http://localhost:8765/access/rs/crew/roster/v1", "-loginURL", "http://localhost:8766/", "-appearance", "light"] }
    let madeUpDay = ["-now", "2026-12-14T17:00:00Z", "-metar", "GMMN 141630Z 33012KT CAVOK 17/09 Q1024 NOSIG;LFPG 141630Z 24004KT 3000 BR BKN006 06/05 Q1021"]

    override func setUp() { continueAfterFailure = false }

    @discardableResult func portal(_ words: String) -> [String: Any] {
        var found: [String: Any] = [:]
        let done = expectation(description: "portal")
        URLSession.shared.dataTask(with: URL(string: "http://localhost:8765/control?\(words)")!) { data, _, _ in
            found = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return found
    }

    func anything(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }

    func see(_ words: String, _ seconds: TimeInterval = 12, line: UInt = #line) {
        if anything(words).waitForExistence(timeout: seconds) { return }
        picture("missing")
        XCTFail("“\(words)” is not on the screen", line: line)
    }

    func picture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func signIn(_ password: String) {
        let user = app.textFields["Username"], secret = app.secureTextFields["Password"]
        XCTAssertTrue(user.waitForExistence(timeout: 30))
        if user.value as? String != "sami" { user.tap(); user.typeText("sami") }
        // Both boxes and the button must stay clear of the keyboard.
        let keys = app.keyboards.firstMatch
        if keys.waitForExistence(timeout: 5) {
            sleep(1)
            XCTAssertLessThan(app.buttons["Get my roster"].frame.maxY, keys.frame.minY - 40, "The keyboard hides the button")
        }
        secret.tap()
        secret.typeText(password + "\n")
    }

    func allow(_ button: String, line: UInt = #line) {
        let button = phone.buttons[button]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "iOS did not ask", line: line)
        button.tap()
    }

    /// Live watch is offered once, after the first sign-in. iOS asks about notifications after the choice, not before.
    func answerTheOffer(_ choice: String = "Not now", picture name: String? = nil) {
        notNow()
        XCTAssertTrue(app.buttons[choice].waitForExistence(timeout: 30), "Live watch was not offered")
        see("Jeppesen does not tell apps when a roster changes")
        sleep(1)
        if let name { picture(name) }
        app.buttons[choice].tap()
        allow("Allow")
    }

    /// iOS may offer to save the password.
    func notNow() { if phone.buttons["Not Now"].waitForExistence(timeout: 2) { phone.buttons["Not Now"].tap() } }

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
        for words in ["Tomorrow, AT 760", "in 14 h", "Casablanca", "Day off"] { see(words) }
        sleep(1)
        picture("02 roster")
        app.swipeUp()
        sleep(1)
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
        picture("08 duty lower")
        app.swipeDown()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Wake up'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["wake time"].waitForExistence(timeout: 10))
        let before = app.staticTexts["wake time"].label
        app.buttons["More, Travel"].tap()
        sleep(1)
        XCTAssertNotEqual(app.staticTexts["wake time"].label, before)
        app.buttons["Less, Travel"].tap()
        sleep(1)
        XCTAssertEqual(app.staticTexts["wake time"].label, before)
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
        pass.tap()
        sleep(2)
        picture("16 duty dark")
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
        XCTAssertTrue(web.textFields.firstMatch.waitForExistence(timeout: 20))
        web.textFields.firstMatch.tap()
        web.textFields.firstMatch.typeText("sami")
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
        see("What Live watch is for")
        see("Watching")
        // Off and on again from Settings.
        let toggle = app.switches["Live watch"].firstMatch
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertTrue(anything("Watching").waitForNonExistence(timeout: 10))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        see("Watching")
        app.buttons["2 min"].tap()
        see("Watching")
        sleep(1)
        picture("30 live watch")

        XCUIDevice.shared.press(.home)
        sleep(20)
        XCTAssertEqual(app.state, .runningBackground, "Live watch must keep the closed app awake")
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
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        picture("41 lock screen")
        XCTAssertTrue(phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Report in'")).firstMatch.waitForExistence(timeout: 10))
    }
}

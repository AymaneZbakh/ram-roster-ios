import Foundation
import Observation
import UIKit
import WidgetKit

/// The present moment. The automatic pictures are taken on a made-up day, so they never change.
enum Now {
    static var date: Date { .now.addingTimeInterval(shift) }
    private static let shift: TimeInterval = {
        #if DEBUG
        if let day = portalDate(UserDefaults.standard.string(forKey: "now")) { return day.timeIntervalSinceNow }
        #endif
        return 0
    }()
}

/// Choices made in Settings, for the code that is not a page. The pages use the same names with @AppStorage.
enum Prefs {
    private static var box: UserDefaults { .standard }
    private static func isOn(_ key: String, _ usual: Bool) -> Bool { box.object(forKey: key) == nil ? usual : box.bool(forKey: key) }
    private static func number(_ key: String, _ usual: Int) -> Int { box.object(forKey: key) == nil ? usual : box.integer(forKey: key) }

    static var times: Times { Times(utc: isOn("utc", true)) }
    static var alerts: Bool { isOn("alerts", true) }
    static var countdown: Bool { isOn("countdown", true) }
    static var liveWatch: Bool { isOn("liveWatch", false) }
    static var liveMinutes: Int { max(2, number("liveMinutes", 5)) }
    static var remind: Bool { isOn("remind", false) }
    static var ready: Int { number("ready", 50) }
    static var travel: Int { number("travel", 50) }
    static var early: Int { number("early", 10) }
    static var appleCalendar: Bool { isOn("appleCalendar", false) }
}

/// Small files on the phone, locked until the phone is unlocked once after a restart.
enum Disk {
    private static let folder: URL = {
        let folder = URL.applicationSupportDirectory.appending(path: "Roster")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appending(path: name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func remove(_ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: name)) }

    static func clear() {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: file) }
    }
}

@MainActor @Observable final class RosterStore {
    /// How a look ended, for the haptics. The number makes two equal endings in a row count twice.
    struct Outcome: Equatable {
        enum Kind { case none, same, changed, failed }
        var kind = Kind.none
        var number = 0
    }

    private(set) var roster: Roster?
    private(set) var changes: [Change]
    /// Flights already flown, kept after CrewAccess stops showing them.
    private(set) var flown: [String: Step]
    private(set) var checked: Date?
    private(set) var problem: PortalError?
    private(set) var checking = false
    private(set) var login: Login?
    private(set) var outcome = Outcome()
    private(set) var readUpTo: Date
    let watch = LiveWatch()
    let crew: CrewBook
    let possible: PossibleFlights
    @ObservationIgnored private var portal = Portal()

    init() {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "fresh") {
            Disk.clear()
            Vault.clear()
            WidgetRoster.clear()
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
        }
        #endif
        crew = CrewBook()
        possible = PossibleFlights()
        roster = Disk.read("roster.json")
        changes = Disk.read("changes.json") ?? []
        flown = Disk.read("flown.json") ?? [:]
        checked = UserDefaults.standard.object(forKey: "checked") as? Date
        readUpTo = UserDefaults.standard.object(forKey: "readUpTo") as? Date ?? .distantPast
        login = Vault.read()
        if roster == nil { checked = nil }
        watch.look = { [weak self] in await self?.lookIfOld(seconds: Prefs.liveMinutes * 60 - 10) }
    }

    // MARK: Signing in and out

    /// Keeps the login only once RAM has accepted it.
    func signIn(_ user: String, _ password: String) async {
        portal = Portal()
        let new = Login(user: user.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        await look(with: new, byHand: true)
    }

    /// RAM's own page was used to finish signing in. Its session takes over.
    func resume(with cookies: [HTTPCookie]) async {
        cookies.forEach(portal.add)
        await look(with: login ?? waiting, byHand: true)
    }

    func signOut() {
        Vault.clear()
        Disk.clear()
        crew.clear()
        possible.clear()
        WidgetRoster.clear()
        watch.stop()
        for choice in ["liveWatch", "watchOffered", "cardOffered"] { UserDefaults.standard.set(false, forKey: choice) }
        (login, waiting, roster, checked, problem, changes, flown) = (nil, nil, nil, nil, nil, [], [:])
        portal = Portal()
        Task { await spread() }
    }

    // MARK: Looking at the roster

    @ObservationIgnored private var waiting: Login?

    func refresh() async {
        guard let login else { return }
        await look(with: login, byHand: true)
    }

    /// An automatic look. Silent unless something changed.
    func lookIfOld(seconds: Int) async {
        // While RAM waits for you on its own page, trying again would send the password every minute.
        guard let login, !login.refused, problem != .needsYou else { return }
        if let checked, problem == nil, Now.date.timeIntervalSince(checked) < Double(seconds) { return }
        await look(with: login, byHand: false)
    }

    private func look(with login: Login?, byHand: Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        let portal = portal
        do {
            // On its own, so leaving the page does not cut it short.
            let new = try await Task { try await portal.fetch(login) }.value
            if let login, login != self.login {
                Vault.save(login)
                self.login = login
            }
            waiting = nil
            let found = take(new)
            problem = nil
            if byHand || !found.isEmpty { end(found.isEmpty ? .same : .changed) }
            if byHand { Task { await crew.sync(new, byHand: true) } }
            if !found.isEmpty, Prefs.alerts { Alerts.send(found, Prefs.times) }
            await spread()
            if let login { Task { await prepareReserve(login) } }
        } catch {
            let new = error as? PortalError ?? .offline
            let isNews = new != problem
            problem = new
            if case .refused = new, let login { refuse(login) }
            if new == .needsYou { waiting = login }
            // Once for an automatic look too, not again every minute.
            if byHand || isNews { end(.failed) }
            if isNews, self.login != nil, UIApplication.shared.applicationState != .active { tellInBackground(new) }
        }
    }

    /// A refused password is never sent again.
    private func refuse(_ old: Login) {
        guard var refused = login, refused == old else { return }
        refused.refused = true
        Vault.save(refused)
        login = refused
    }

    /// Your seat and your aircraft, for the flights a reserve could be called for.
    var reach: Reach { roster.map { Reach($0, flights: allFlights) } ?? Reach() }

    /// The flights of a reserve of the next 24 hours are fetched before you open it.
    private func prepareReserve(_ login: Login) async {
        let now = Now.date
        guard UIApplication.shared.applicationState == .active,
              let duty = roster?.duties.first(where: { $0.kind == .standby && $0.end.addingTimeInterval(Reach.after) > now && $0.start < now.addingTimeInterval(86400) }) else { return }
        if case .refused? = await possible.prepare(duty, portal, login) { refuse(login) }
    }

    /// Whether RAM answered.
    func lookForFlights(_ duty: Duty, again: Bool = false) async -> Bool {
        // Never while the roster is being fetched: both could send the password at the same time.
        while checking, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
        guard let login, !login.refused, problem != .needsYou, !Task.isCancelled else { return false }
        await possible.look(duty, reach, portal, login, again: again)
        let trouble = possible.problems[PossibleFlights.key(duty)]
        if case .refused? = trouble { refuse(login) }
        return trouble == nil
    }

    private func end(_ kind: Outcome.Kind) { outcome = Outcome(kind: kind, number: outcome.number + 1) }

    /// Alerts would stop without a word if only the open app said this.
    private func tellInBackground(_ problem: PortalError) {
        switch problem {
        case .refused: Alerts.send("RAM refused your login", "Open Roster and sign in again. Changes are not being checked.", id: "login")
        case .needsYou, .signedOut: Alerts.send("RAM asks you to sign in", "Open Roster to continue. Changes are not being checked.", id: "login")
        default: break
        }
    }

    private func take(_ new: Roster) -> [Change] {
        let now = Now.date, samePilot = roster?.crewId == new.crewId, old = samePilot ? roster : nil
        let found = old.map { new.changes(since: $0, now: now) } ?? []
        // Another pilot's login: nothing of the first one stays.
        let stays = samePilot || roster == nil
        if !stays { crew.clear(); possible.clear() }
        let history = Array((found + (stays ? changes : [])).prefix(200))
        var past = stays ? flown : [:]
        for flight in (old?.flights ?? []) + new.flights where flight.end < now {
            past[flight.key] = flight.cancelled ? nil : flight
        }
        let limit = now.addingTimeInterval(-400 * 86400)
        past = past.filter { $0.value.end > limit }
        // Most refreshes bring nothing new. Then no page is drawn again and no file is written.
        if roster != new { roster = new; Disk.save(new, "roster.json") }
        if changes != history { changes = history; Disk.save(history, "changes.json") }
        if flown != past { flown = past; Disk.save(past, "flown.json") }
        checked = now
        UserDefaults.standard.set(now, forKey: "checked")
        return found
    }

    /// Brings everything outside the app up to date: widget, countdown, reminders, iPhone Calendar.
    func spread() async {
        let now = Now.date, coming = roster?.coming(now) ?? []
        let new = WidgetRoster(coming, now, utc: Prefs.times.isUTC)
        if new != WidgetRoster.read() {
            new.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
        await Countdown.update(coming, on: Prefs.countdown, times: Prefs.times)
        await Alerts.plan(Prefs.remind ? WakePlan.reminders(coming.map(\.duty), ready: Prefs.ready, travel: Prefs.travel, early: Prefs.early, now: now) : [])
        // On its own: a slow answer of the service must not hold up the next look.
        Task { await crew.sync(roster) }
        if Prefs.appleCalendar, let roster { await AppleCalendar.shared.sync(roster) }
    }

    // MARK: What changed

    /// Changes not looked at yet, about duties still to come.
    var news: [Change] { changes.filter { $0.seen > readUpTo && $0.date > Now.date } }

    func markRead() {
        readUpTo = Now.date
        UserDefaults.standard.set(readUpTo, forKey: "readUpTo")
        Alerts.clear("login")
    }

    /// The flights to mark "Moved" or "New" in the month, for two days.
    var marks: [String: String] {
        let recent = changes.filter { $0.seen > Now.date.addingTimeInterval(-2 * 86400) }
        return recent.reversed().reduce(into: [:]) { marks, change in
            marks[change.key] = switch change.kind {
            case .added: "New"
            case .moved: "Moved"
            case .report: "Report moved"
            case .pilot, .crew: "Crew changed"
            case .tail: "New registration"
            case .removed, .cancelled, .month: nil
            }
        }
    }

    /// Every flight known, flown or still to come, once each.
    var allFlights: [Step] {
        var all = flown
        for flight in roster?.flights ?? [] { all[flight.key] = flight.cancelled ? nil : flight }
        return all.values.sorted { $0.start < $1.start }
    }
}

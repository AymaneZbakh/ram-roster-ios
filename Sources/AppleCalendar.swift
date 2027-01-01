import EventKit
import UIKit

/// Copies the roster into one calendar of the iPhone, named "Roster". The app never touches another calendar.
/// An actor, so none of it runs where the screen is drawn: iOS can take many seconds to answer, and the app would stand still.
actor AppleCalendar {
    static let shared = AppleCalendar()
    /// Made at its first use, and so in the background too.
    private lazy var store = EKEventStore()
    /// The last copy made. A refresh every minute that brings nothing new must not go through the calendar each time.
    private var done: (events: Set<Event>, at: Date)?

    func ask() async -> Bool {
        guard (try? await store.requestFullAccessToEvents()) == true else { return false }
        // The accounts of the phone show up only after this.
        store.reset()
        done = nil
        return true
    }

    struct Event: Hashable {
        var title: String
        var place = ""
        var notes = ""
        var start: Date
        var end: Date
        var allDay = false

        func matches(_ event: EKEvent) -> Bool {
            guard title == event.title, place == event.location ?? "", notes == event.notes ?? "", allDay == event.isAllDay else { return false }
            if !allDay { return start == event.startDate && end == event.endDate }
            let calendar = Calendar.current
            return calendar.isDate(start, inSameDayAs: event.startDate) && calendar.isDate(end, inSameDayAs: event.endDate)
        }
    }

    /// Written the way the Roster-import calendar does: an entry for each flight with its aircraft and crew, one for each layover
    /// with its hotel, one for any other duty. The written times are UTC. The entry itself is at the true time everywhere.
    static func events(_ roster: Roster) -> [Event] {
        roster.duties.flatMap { duty -> [Event] in
            let role = duty.role.isEmpty ? "" : " (\(duty.role))"
            guard duty.kind == .flight else { return [event(duty, role)] }
            // Without any flight left, the layovers are gone too.
            guard duty.flights.contains(where: { !$0.cancelled }) else { return [] }
            return duty.steps.compactMap { step -> Event? in
                switch step.kind {
                case .flight where step.cancelled: return nil
                case .flight:
                    let number = step.number.replacing(" ", with: ""), route = "\(step.from) → \(step.to)", leaves = utc.time(step.start)
                    let plane = [step.aircraft, step.tail].filter { !$0.isEmpty }.joined(separator: " ")
                    let line = [number, route, "\(leaves)–\(utc.time(step.end))", plane, step.status.isEmpty ? "" : "[\(step.status)]"].filter { !$0.isEmpty }.joined(separator: "  ")
                    let crew = lines(step.crew)
                    return Event(title: "✈ \(number) \(route) · \(leaves)\(role)", place: step.from, notes: ([allUTC, line] + (crew.isEmpty ? [] : ["──────────"] + crew)).joined(separator: "\n"), start: step.start, end: step.end)
                case .layover:
                    return Event(title: "🏨 Layover · \(step.from)", place: step.from, notes: notes(duty, step.minutes, step.hotel.isEmpty ? [] : ["Hotel: \(step.hotel)"]), start: step.start, end: step.end)
                case .ground:
                    return Event(title: "🗓 \(step.label.isEmpty ? duty.title : step.label)\(role)", place: step.from, notes: notes(duty, step.minutes), start: step.start, end: step.end)
                case .report, .debrief, .transport: return nil
                }
            }
        }
    }

    private static let utc = Times(utc: true), allUTC = "All times UTC/Zulu"

    private static func event(_ duty: Duty, _ role: String) -> Event {
        let icon = switch duty.kind {
        case .standby: "🔁"
        case .training: "📚"
        case .medical: "🏥"
        case .flight, .leave, .off, .other: "🗓"
        }
        let code = duty.details.isEmpty ? [] : ["Code: \(duty.code) — \(duty.details)"]
        var event = Event(title: "\(icon) \(duty.title)\(role)", place: duty.steps.first?.from ?? "", notes: notes(duty, Int(duty.end.timeIntervalSince(duty.start) / 60), code + (duty.kind == .training ? lines(duty.crew) : [])),
                          start: duty.start, end: duty.end, allDay: duty.allDay)
        if duty.allDay {
            // An all-day entry belongs to a date, not to a moment: it is written at noon so no time zone moves it.
            let first = Day(duty.start, .gmt), last = max(first, Day(duty.end.addingTimeInterval(-1), .gmt))
            (event.start, event.end) = (first.start(.current).addingTimeInterval(43200), last.start(.current).addingTimeInterval(43200))
        }
        return event
    }

    private static func notes(_ duty: Duty, _ minutes: Int, _ more: [String] = []) -> String {
        ([allUTC] + (duty.trip.isEmpty ? [] : ["Trip: \(duty.trip)"]) + ["Duration: \(hm(minutes))h"] + more).joined(separator: "\n")
    }

    /// The pilots, the examiner of a simulator and the purser, with their crew numbers.
    private static func lines(_ crew: [Mate]) -> [String] {
        ["CDB", "OPL", "FO", "EP", "EF", "CC"].flatMap { position in crew.filter { $0.position == position } }.map { "\($0.position): \($0.name.uppercased()) (\($0.id))" }
    }

    func sync(_ roster: Roster) {
        let wanted = Set(Self.events(roster))
        if let done, done.events == wanted, done.at > Date.now.addingTimeInterval(-900) { return }
        // Looked at here as well: the switch may have been turned off while this was waiting.
        guard Prefs.appleCalendar, EKEventStore.authorizationStatus(for: .event) == .fullAccess, let calendar = own() else { return }
        guard let from = wanted.map(\.start).min(), let to = wanted.map(\.end).max() else { return }
        // A day more on each side. Older events stay as a record.
        let there = store.events(matching: store.predicateForEvents(withStart: from.addingTimeInterval(-86400), end: to.addingTimeInterval(86400), calendars: [calendar]))
        var kept: Set<Event> = []
        for event in there {
            let copy = wanted.first { $0.matches(event) }
            if let copy, kept.insert(copy).inserted { continue }
            try? store.remove(event, span: .thisEvent, commit: false)
        }
        for event in wanted.subtracting(kept) {
            let new = EKEvent(eventStore: store)
            (new.title, new.startDate, new.endDate, new.isAllDay, new.calendar) = (event.title, event.start, event.end, event.allDay, calendar)
            (new.location, new.notes) = (event.place, event.notes)
            try? store.save(new, span: .thisEvent, commit: false)
        }
        if (try? store.commit()) != nil { done = (wanted, Date.now) }
    }

    func remove() {
        done = nil
        guard let id = UserDefaults.standard.string(forKey: "calendarID"), let calendar = store.calendar(withIdentifier: id) else { return }
        try? store.removeCalendar(calendar, commit: true)
        UserDefaults.standard.removeObject(forKey: "calendarID")
    }

    /// True when the calendar is in iCloud, where it can be shared with a link.
    var isInCloud: Bool { own(create: false)?.source.sourceType == .calDAV }

    /// The calendar the app made on your other device, brought here by iCloud, or before the app was installed again. With a second one every flight would show twice.
    /// A calendar of yours that only has the same name holds other entries, and is left alone.
    private func isOurs(_ calendar: EKCalendar) -> Bool {
        guard calendar.title == "Roster", calendar.allowsContentModifications else { return false }
        let events = store.events(matching: store.predicateForEvents(withStart: Date.now.addingTimeInterval(-400 * 86400), end: Date.now.addingTimeInterval(400 * 86400), calendars: [calendar]))
        return !events.isEmpty && events.allSatisfy { ($0.notes ?? "").hasPrefix(Self.allUTC) }
    }

    private func own(create: Bool = true) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: "calendarID"), let calendar = store.calendar(withIdentifier: id) { return calendar }
        guard create else { return nil }
        if let made = store.calendars(for: .event).first(where: { isOurs($0) }) {
            UserDefaults.standard.set(made.calendarIdentifier, forKey: "calendarID")
            return made
        }
        let new = EKCalendar(for: .event, eventStore: store)
        new.title = "Roster"
        new.cgColor = UIColor(red: 200 / 255, green: 16 / 255, blue: 46 / 255, alpha: 1).cgColor
        // iCloud first, because only there can it be shared. Then whatever the phone uses, then the phone itself.
        let cloud = store.sources.filter { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }
        let places = cloud + [store.defaultCalendarForNewEvents?.source].compactMap { $0 } + store.sources.filter { $0.sourceType == .local }
        for place in places {
            new.source = place
            if (try? store.saveCalendar(new, commit: true)) != nil {
                UserDefaults.standard.set(new.calendarIdentifier, forKey: "calendarID")
                return new
            }
        }
        return nil
    }
}

import EventKit
import UIKit

/// Copies the roster into one calendar of the iPhone, named "RAM Roster". The app never touches another calendar.
@MainActor final class AppleCalendar {
    static let shared = AppleCalendar()
    private let store = EKEventStore()

    func ask() async -> Bool {
        guard (try? await store.requestFullAccessToEvents()) == true else { return false }
        // The accounts of the phone show up only after this.
        store.reset()
        return true
    }

    struct Event: Hashable {
        var title: String
        var start: Date
        var end: Date
        var allDay = false

        func matches(_ event: EKEvent) -> Bool {
            guard title == event.title, allDay == event.isAllDay else { return false }
            if !allDay { return start == event.startDate && end == event.endDate }
            let calendar = Calendar.current
            return calendar.isDate(start, inSameDayAs: event.startDate) && calendar.isDate(end, inSameDayAs: event.endDate)
        }
    }

    /// No colleague's name: this calendar can be shared.
    static func events(_ roster: Roster) -> [Event] {
        roster.duties.flatMap { duty -> [Event] in
            if duty.steps.isEmpty {
                if !duty.allDay { return [Event(title: duty.title, start: duty.start, end: duty.end)] }
                // An all-day event belongs to a date, not to a moment: it is written at noon so no time zone moves it.
                let first = Day(duty.start, .gmt), last = max(first, Day(duty.end.addingTimeInterval(-1), .gmt))
                return [Event(title: duty.title, start: first.start(.current).addingTimeInterval(43200), end: last.start(.current).addingTimeInterval(43200), allDay: true)]
            }
            return duty.steps.compactMap { step in
                switch step.kind {
                case .flight: step.cancelled ? nil : Event(title: "\(step.number) \(step.from) → \(step.to)", start: step.start, end: step.end)
                case .layover: Event(title: "Layover \(Airports.city(step.from))", start: step.start, end: step.end)
                case .ground: Event(title: duty.kind == .flight ? step.label : duty.title, start: step.start, end: step.end)
                case .report, .debrief, .transport: nil
                }
            }
        }
    }

    func sync(_ roster: Roster) async {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let calendar = own() else { return }
        let wanted = Set(Self.events(roster))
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
            try? store.save(new, span: .thisEvent, commit: false)
        }
        try? store.commit()
    }

    func remove() {
        guard let id = UserDefaults.standard.string(forKey: "calendarID"), let calendar = store.calendar(withIdentifier: id) else { return }
        try? store.removeCalendar(calendar, commit: true)
        UserDefaults.standard.removeObject(forKey: "calendarID")
    }

    /// True when the calendar is in iCloud, where it can be shared with a link.
    var isInCloud: Bool { own(create: false)?.source.sourceType == .calDAV }

    private func own(create: Bool = true) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: "calendarID"), let calendar = store.calendar(withIdentifier: id) { return calendar }
        guard create else { return nil }
        let new = EKCalendar(for: .event, eventStore: store)
        new.title = "RAM Roster"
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

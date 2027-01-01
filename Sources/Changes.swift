import Foundation

/// One difference between two versions of the roster.
struct Change: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case added, removed, cancelled, moved, report, pilot, crew, tail, month }

    var id = UUID()
    var kind: Kind
    /// "AT 832" or "Reserve 3"
    var name: String
    var route = ""
    var key: String
    /// Before and after. Only one of the two for something added or removed.
    var old: Span?
    var new: Span?
    /// The people or the registration before and after. "pilot" is only in changes found by older versions.
    var oldPilot = ""
    var newPilot = ""
    var seen: Date

    struct Span: Codable, Hashable {
        var start: Date
        var end: Date
    }

    var date: Date { (new ?? old)?.start ?? seen }

    var title: String {
        switch kind {
        case .added: "\(name) added"
        case .removed: "\(name) removed"
        case .cancelled: "\(name) cancelled"
        case .moved: "\(name) moved"
        case .report: "\(name): report time moved"
        case .pilot: "\(name): other pilot changed"
        case .crew: "\(name): crew changed"
        case .tail: "\(name): registration changed"
        case .month: "\(name) roster is out"
        }
    }

    /// The values before and after, when both are worth showing.
    func values(_ times: Times) -> (old: String, new: String)? {
        switch kind {
        case .pilot, .crew, .tail: return (oldPilot, newPilot)
        case .moved, .report:
            guard let old, let new else { return nil }
            if times.day(old.start) != times.day(new.start) { return ("\(Times.short(times.day(old.start))) \(times.time(old.start))", "\(Times.short(times.day(new.start))) \(times.time(new.start))") }
            // Only the landing moved.
            if abs(old.start.timeIntervalSince(new.start)) < Self.worth { return ("lands \(times.time(old.end))", "lands \(times.time(new.end))") }
            return (times.time(old.start), times.time(new.start))
        default: return nil
        }
    }

    /// One line for the Lock Screen. No colleague is named there.
    func line(_ times: Times) -> String {
        let day = Times.dated(times.day(date)), zone = times.isUTC ? " UTC" : ""
        if kind == .month { return "\(route), the first on \(day)" }
        if kind == .tail { return "\(day), \(oldPilot) → \(newPilot)" }
        let people = kind == .pilot || kind == .crew
        if !people, let (old, new) = values(times) { return "\(day), \(old) → \(new)\(zone)" }
        guard !people, let span = new ?? old else { return route.isEmpty ? day : "\(day), \(route)" }
        return [day, route, times.span(span.start, span.end) + zone].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static let worth: TimeInterval = 5 * 60
}

private struct Item {
    var name: String
    var route = ""
    var span: Change.Span
    var report: Date?
    var cancelled = false
    var tail = ""
    var crew: [Mate] = []
}

extension Roster {
    /// What can change: every flight, and every other duty as a whole.
    private var items: [String: Item] {
        var items: [String: Item] = [:]
        for duty in duties where duty.kind != .off {
            if duty.flights.isEmpty { items[duty.id] = Item(name: duty.title, span: .init(start: duty.start, end: duty.end)) }
            for (n, flight) in duty.flights.enumerated() {
                items[flight.key] = Item(name: flight.number, route: "\(flight.from) → \(flight.to)", span: .init(start: flight.start, end: flight.end),
                                         report: n == 0 ? duty.report : nil, cancelled: flight.cancelled, tail: flight.tail, crew: flight.crew.filter { $0.id != crewId && $0.position != "DH" })
            }
        }
        return items
    }

    /// The months this roster brings for the first time, with their new duties. A simulator or the end of a trip can be known
    /// before the rest, so one or two duties do not make a month known.
    private func newMonths(since old: Roster, now: Date) -> [Month: [Duty]] {
        func month(_ duty: Duty) -> Month { Month(Day(duty.start, .gmt)) }
        let before = Dictionary(grouping: old.duties.filter { !$0.isFree }, by: month), today = Month(Day(now, .gmt))
        var found: [Month: [Duty]] = [:]
        for (one, duties) in Dictionary(grouping: self.duties.filter { !$0.isFree && $0.start > now }, by: month) {
            let known = before[one] ?? []
            let new = duties.filter { duty in !known.contains { $0.id == duty.id } }
            // RAM can be late: the month may have begun already, but then nothing at all of it was there.
            let isNew = one > today ? known.count < 3 : !old.duties.contains { month($0) == one }
            if isNew, new.count >= 3 { found[one] = new }
        }
        return found
    }

    /// The differences that still matter: after departure nothing is news any more.
    func changes(since old: Roster, now: Date) -> [Change] {
        let before = old.items, after = items
        var found: [Change] = [], inNewMonth: Set<String> = []
        // A new month is one piece of news, not thirty added duties.
        for (month, duties) in newMonths(since: old, now: now) {
            guard let start = duties.map(\.start).min(), let end = duties.map(\.end).max() else { continue }
            found.append(Change(kind: .month, name: Times.name(month), route: "\(duties.count) duties", key: "month-\(month.year)-\(month.month)", new: .init(start: start, end: end), seen: now))
            for duty in duties { inNewMonth.formUnion(duty.flights.isEmpty ? [duty.id] : duty.flights.map(\.key)) }
        }
        for (key, item) in after where item.span.start > now || item.cancelled && (before[key]?.span.start ?? .distantPast) > now {
            func change(_ kind: Change.Kind, _ was: Item?) -> Change {
                Change(kind: kind, name: item.name, route: item.route, key: key, old: was?.span, new: item.span, seen: now)
            }
            guard let was = before[key] else {
                if !item.cancelled, !inNewMonth.contains(key) { found.append(change(.added, nil)) }
                continue
            }
            let moved = max(abs(item.span.start.timeIntervalSince(was.span.start)), abs(item.span.end.timeIntervalSince(was.span.end)))
            if item.cancelled != was.cancelled {
                found.append(change(item.cancelled ? .cancelled : .added, was))
            } else if item.cancelled {
                continue
            } else if moved >= Change.worth {
                found.append(change(.moved, was))
            } else if let report = item.report, let earlier = was.report, abs(report.timeIntervalSince(earlier)) >= Change.worth {
                var shift = change(.report, was)
                (shift.old, shift.new) = (.init(start: earlier, end: was.span.end), .init(start: report, end: item.span.end))
                found.append(shift)
            }
            // Cockpit and cabin apart: a cabin crew named for the first time is not a change.
            var gone: [Mate] = [], come: [Mate] = []
            for cockpit in [true, false] {
                func part(_ crew: [Mate]) -> [Mate] { crew.filter { ($0.isPilot || $0.position == "EF") == cockpit } }
                let old = part(was.crew), new = part(item.crew)
                guard !old.isEmpty, !new.isEmpty else { continue }
                gone += old.filter { one in !new.contains { $0.id == one.id } }
                come += new.filter { one in !old.contains { $0.id == one.id } }
            }
            if !gone.isEmpty || !come.isEmpty {
                var swap = change(.crew, was)
                swap.oldPilot = gone.map(\.name).joined(separator: ", ")
                swap.newPilot = come.map(\.name).joined(separator: ", ")
                found.append(swap)
            }
            if !item.tail.isEmpty, !was.tail.isEmpty, item.tail != was.tail {
                var swap = change(.tail, was)
                (swap.oldPilot, swap.newPilot) = (was.tail, item.tail)
                found.append(swap)
            }
        }
        for (key, item) in before where after[key] == nil && item.span.start > now && !item.cancelled {
            found.append(Change(kind: .removed, name: item.name, route: item.route, key: key, old: item.span, seen: now))
        }
        return found.sorted { ($0.date, $0.name) < ($1.date, $1.name) }
    }
}

extension [Change] {
    /// The alert for everything found in one look. A new month is said first.
    func alert(_ times: Times) -> (title: String, body: String)? {
        guard let one = first else { return nil }
        if let month = first(where: { $0.kind == .month }) {
            return (month.title, month.line(times) + (count == 1 ? "" : "\nand \(count - 1) more \(count == 2 ? "change" : "changes")"))
        }
        if count == 1 { return (one.title, one.line(times)) }
        let lines = prefix(3).map { "\($0.title), \(Times.dated(times.day($0.date)))" }
        return ("\(count) roster changes", (lines + (count > 3 ? ["and \(count - 3) more"] : [])).joined(separator: "\n"))
    }
}

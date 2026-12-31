import Foundation

/// What a line of the month or a label of the calendar stands for.
struct Entry: Hashable {
    enum Color: Hashable { case flight, layover, standby, training, medical, free, other }

    var color: Color
    var title: String
    var note = ""
    var time = ""
    var length = ""
    /// Short text for the calendar grid.
    var tag = ""
    var route: [String] = []
    var key = ""
    var cancelled = false
    /// The duty to open when this line is touched.
    var duty: String?
}

/// One line of the month: a day, or several days in a row with nothing to do.
struct Row: Hashable, Identifiable {
    var days: [Day]
    var entries: [Entry]
    var id: Day { days[0] }
    var isCalm: Bool { entries.count == 1 && entries[0].color == .free && entries[0].time.isEmpty }
}

/// What a day carries in the calendar. Days with the same key belong together.
struct Band: Equatable {
    var color: Entry.Color
    var tag: String
    var key: String
}

/// A trip in the calendar, or days off in a row: one piece for each week it touches.
struct Ribbon: Equatable {
    var color: Entry.Color
    var tag: String
    var key: String
    var first: Day
    var last: Day
    /// False where it comes from the week before or goes on in the next one.
    var starts: Bool
    var ends: Bool
}

struct Totals: Equatable {
    var block = 0
    var flights = 0
    var free = 0
}

/// The duty for the red card, and the flight of it that comes next.
struct Next: Equatable {
    var duty: Duty
    var flight: Step?
}

extension Roster {
    /// The days a duty covers. Whole days are written in UTC by the portal, whatever the phone's zone.
    private func days(_ duty: Duty, _ times: Times) -> ClosedRange<Day> {
        let zone = duty.allDay ? TimeZone.gmt : times.zone
        let first = Day(duty.start, zone)
        // A day that ends at midnight does not touch the next one.
        return first...max(first, Day(duty.end.addingTimeInterval(-1), zone))
    }

    func entries(on day: Day, _ times: Times) -> [(duty: Duty, entry: Entry)] {
        duties.flatMap { duty -> [(Duty, Entry)] in
            guard days(duty, times).contains(day) else { return [] }
            if duty.steps.isEmpty {
                guard duty.allDay || times.day(duty.start) == day else { return [] }
                return [(duty, Entry(duty, times))]
            }
            // The report time goes without saying, unless its flight leaves after midnight: then the evening before is not free.
            let shown = duty.steps.indices.filter { n in
                let step = duty.steps[n]
                guard step.kind == .report else { return step.kind != .debrief }
                return n + 1 < duty.steps.count && times.day(duty.steps[n + 1].start) > times.day(step.start)
            }.map { duty.steps[$0] }
            let today = shown.filter { times.day($0.start) == day }
            if !today.isEmpty { return today.map { (duty, Entry($0, duty, times)) } }
            // Nothing starts today, but a flight lands or the layover goes on.
            guard let going = shown.last(where: { $0.kind != .report && times.day($0.start) < day && times.day($0.end) >= day }) else { return [] }
            var entry = Entry(going, duty, times)
            if going.kind == .flight { (entry.time, entry.length) = ("Lands \(times.time(going.end))", "") }
            return [(duty, entry)]
        }
    }

    /// Free days in a row share one line. Today always has its own.
    func rows(_ month: Month, _ times: Times, today: Day) -> [Row] {
        guard let first = firstDay(times), let last = lastDay(times) else { return [] }
        var rows: [Row] = []
        for day in month.days {
            let found = entries(on: day, times)
            let row = found.isEmpty
                ? Row(days: [day], entries: [Entry(color: .free, title: day < first || day > last ? "Nothing in the roster" : "No duty")])
                : Row(days: [day], entries: found.map(\.entry))
            if let before = rows.last, before.isCalm, row.isCalm, day != today, before.days.last != today, before.entries[0].title == row.entries[0].title {
                rows[rows.count - 1].days.append(day)
            } else {
                rows.append(row)
            }
        }
        return rows
    }

    func totals(_ month: Month, _ times: Times) -> Totals {
        var totals = Totals()
        for flight in flights where Month(times.day(flight.start)) == month && !flight.cancelled && !flight.passenger {
            totals.block += flight.block
            totals.flights += 1
        }
        if let first = firstDay(times), let last = lastDay(times) {
            let busy = duties.filter { !$0.isFree }.map { days($0, times) }
            totals.free = month.days.filter { day in day >= first && day <= last && !busy.contains { $0.contains(day) } }.count
        }
        return totals
    }

    func band(on day: Day, _ times: Times) -> Band? {
        let here = duties.filter { days($0, times).contains(day) }
        guard let duty = here.first(where: { !$0.isFree }) ?? here.first else { return nil }
        let entry = Entry(duty, times), tag = duty.kind == .flight ? duty.destination : entry.tag
        // The portal writes each whole day of leave on its own. In the calendar they are one.
        return Band(color: entry.color, tag: tag, key: duty.allDay ? tag : duty.id)
    }

    func ribbons(_ month: Month, _ times: Times) -> [Ribbon] {
        // With the day before and the day after the month, to know what goes on there.
        let days = (-1...month.days.count).map(month.first.adding), bands = days.map { band(on: $0, times) }
        var ribbons: [Ribbon] = []
        for n in 1..<(days.count - 1) {
            guard let band = bands[n] else { continue }
            let starts = bands[n - 1]?.key != band.key, ends = bands[n + 1]?.key != band.key
            if !starts, n > 1, days[n].weekday > 0 {
                ribbons[ribbons.count - 1].last = days[n]
                ribbons[ribbons.count - 1].ends = ends
            } else {
                ribbons.append(Ribbon(color: band.color, tag: band.tag, key: band.key, first: days[n], last: days[n], starts: starts, ends: ends))
            }
        }
        return ribbons
    }

    var flights: [Step] { duties.flatMap(\.flights) }

    /// The first duty that is not over yet. Free days do not count.
    func next(_ now: Date) -> Next? { coming(now).first }

    func coming(_ now: Date) -> [Next] {
        duties.filter { !$0.isFree && $0.end > now && !($0.kind == .flight && $0.flights.allSatisfy(\.cancelled)) }.map { duty in
            let left = duty.flights.filter { !$0.cancelled }
            return Next(duty: duty, flight: left.first { $0.end > now } ?? left.last)
        }
    }

    /// The last day the roster says anything about.
    func lastDay(_ times: Times) -> Day? { duties.map { days($0, times).upperBound }.max() }
    func firstDay(_ times: Times) -> Day? { duties.map { days($0, times).lowerBound }.min() }
}

extension Entry {
    init(_ duty: Duty, _ times: Times) {
        let colors: [Duty.Kind: Color] = [.flight: .flight, .standby: .standby, .training: .training, .medical: .medical, .leave: .free, .off: .free, .other: .other]
        let tags: [Duty.Kind: String] = [.leave: "Leave", .off: "Off", .medical: "Med"]
        self.init(color: colors[duty.kind]!, title: duty.title, tag: tags[duty.kind] ?? (duty.title == "Simulator" ? "SIM" : duty.code.isEmpty ? "Duty" : duty.code), key: duty.id, duty: duty.isFree ? nil : duty.id)
        if duty.title != duty.code, !duty.isFree { note = duty.code }
        if !duty.allDay {
            time = times.span(duty.start, duty.end)
            length = hm(Int(duty.end.timeIntervalSince(duty.start) / 60))
        }
    }

    init(_ step: Step, _ duty: Duty, _ times: Times) {
        switch step.kind {
        case .flight:
            self.init(color: .flight, title: "\(step.from) → \(step.to)", note: step.number + (step.passenger ? ", passenger" : ""), time: times.span(step.start, step.end),
                      length: hm(step.block), tag: step.to, route: [step.from, step.to], key: step.key, cancelled: step.cancelled, duty: duty.id)
        case .report:
            self.init(color: Entry(duty, times).color, title: step.from.isEmpty ? "Report" : "Report at \(step.from)", time: times.time(step.start), duty: duty.id)
        case .layover:
            self.init(color: .layover, title: "Layover \(step.from)", note: hm(step.minutes), tag: step.from, duty: duty.id)
        case .transport:
            self.init(color: .other, title: "\(step.from) → \(step.to)", note: step.label.isEmpty ? "Transport" : step.label, time: times.span(step.start, step.end), length: hm(step.minutes), tag: "Taxi", duty: duty.id)
        default:
            self.init(duty, times)
            time = times.span(step.start, step.end)
            length = hm(step.minutes)
            if duty.kind == .flight { (title, note, color) = (step.label.isEmpty ? "Ground duty" : step.label, "", .other) }
        }
    }
}

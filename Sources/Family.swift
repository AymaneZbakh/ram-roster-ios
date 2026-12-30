import Foundation

/// The message for the family: when you leave, when you are back. In Casablanca time, without flight numbers or colleagues.
enum Family {
    static func message(_ duty: Duty) -> String {
        let home = Times(zone: .casablanca)
        func at(_ date: Date) -> String { "on \(Times.long(home.day(date))) at \(home.time(date))" }

        let flights = duty.flights.filter { !$0.cancelled }
        guard let first = flights.first, let last = flights.last else {
            if duty.allDay { return "\(duty.title) on \(Times.long(Day(duty.start, .gmt)))." }
            return "\(duty.title) on \(Times.long(home.day(duty.start))), from \(home.time(duty.start)) to \(home.time(duty.end))."
        }
        let nights = duty.steps.filter { $0.kind == .layover }.compactMap { stay -> (city: String, count: Int)? in
            // A night is one where you are there at 4 in the morning: landing at 02:00 and leaving that evening is one.
            let count = home.day(stay.start.addingTimeInterval(-4 * 3600)).days(to: home.day(stay.end.addingTimeInterval(-4 * 3600)))
            return count > 0 ? (Airports.city(stay.from), count) : nil
        }
        // A day of short flights: the farthest place is not known, so all of them are named once.
        var cities: [String] = nights.map(\.city)
        if cities.isEmpty { cities = flights.map { Airports.city($0.to) }.filter { $0 != Airports.city(first.from) } }
        cities = cities.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if cities.isEmpty { cities = [Airports.city(last.to)] }

        var parts = ["Flying to \(list(cities)) \(at(first.start))."]
        let total = nights.map(\.count).reduce(0, +)
        if total == 1 { parts.append("One night there.") }
        if total > 1 { parts.append("\(total) nights away.") }
        let end = Airports.city(last.to), sameDay = home.day(first.start) == home.day(last.end)
        let back = end == Airports.city(first.from) ? "Back in \(end)" : "Arriving in \(end)"
        parts.append(sameDay ? "\(back) the same day at \(home.time(last.end))." : "\(back) \(at(last.end)).")
        return parts.joined(separator: " ")
    }

    private static func list(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}

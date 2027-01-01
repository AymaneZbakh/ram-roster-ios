import Foundation

/// Block hours over a sliding period, and the colleagues flown with. Both come from the flights the app has seen.
extension [Step] {
    /// Flights that started in the period and are over. Flights as a passenger do not count.
    func block(from: Date, to: Date) -> Int {
        filter { $0.start > from && $0.end <= to && !$0.passenger && !$0.cancelled }.map(\.block).reduce(0, +)
    }
}

struct Colleague: Identifiable, Hashable {
    var mate: Mate
    var next: Step?
    var flown = 0
    var id: String { mate.id.isEmpty ? mate.name : mate.id }

    static let positions = ["CDB", "FO", "CC", "CA"]
    /// The button this person stands under.
    var group: String { Self.positions.contains(mate.role) ? mate.role : mate.position == "EF" ? "EF" : "Other" }

    static func all(_ flights: [Step], me: String, now: Date) -> [Colleague] {
        var found: [String: Colleague] = [:]
        for flight in flights.sorted(by: { $0.start < $1.start }) where !flight.cancelled {
            for mate in flight.crew where mate.id != me && !mate.name.isEmpty {
                var one = found[Colleague(mate: mate).id] ?? Colleague(mate: mate)
                // Someone who once travelled as a passenger keeps the job they have on their own flights.
                if mate.position != "DH" || one.mate.position == "DH" { one.mate = mate }
                if flight.end <= now { one.flown += 1 } else if one.next == nil { one.next = flight }
                found[one.id] = one
            }
        }
        return found.values.sorted { ($0.next?.start ?? .distantFuture, $0.mate.last, $0.mate.first) < ($1.next?.start ?? .distantFuture, $1.mate.last, $1.mate.first) }
    }
}

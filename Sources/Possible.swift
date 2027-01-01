import Foundation
import Observation

/// A flight of RAM's timetable, which a reserve could be called for.
struct OpenFlight: Hashable, Identifiable {
    var number: String
    var carrier: String
    var from: String
    var to: String
    var start: Date
    var end: Date
    var aircraft: String

    var id: String { "\(carrier)\(number)-\(Int(start.timeIntervalSince1970))-\(from)" }
}

/// Somebody already on such a flight, with whatever else RAM writes next to the name.
struct Seat: Hashable, Identifiable {
    var mate: Mate
    var tag = ""
    var id: String { mate.id }
}

/// What the flights are filtered by. It comes from your own roster, there is nothing to set.
struct Reach: Hashable {
    /// "CDB", "FO", "CC" or "CA". Empty while the roster does not say.
    var seat = ""
    var families: Set<String> = []

    var isCabin: Bool { Self.isCabin(seat) }
    var words: String { (families.sorted() + [seat]).filter { !$0.isEmpty }.joined(separator: ", ") }

    /// A call can still come for a flight that leaves this long after the reserve ends.
    static let after: TimeInterval = 105 * 60

    init(seat: String = "", families: Set<String> = []) { (self.seat, self.families) = (seat, families) }

    init(_ roster: Roster, flights: [Step]) {
        let me = roster.crewId
        let own = roster.duties.flatMap { duty in [duty.role] + (duty.flights.flatMap(\.crew) + duty.crew).filter { $0.id == me }.map(\.position) }
        let counts = own.map { Mate(id: "", first: "", last: "", position: $0).role }.filter { ["CDB", "FO", "CC", "CA"].contains($0) }.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        seat = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
        let flown = flights.filter { !$0.passenger && !$0.aircraft.isEmpty }.sorted { $0.start < $1.start }.map { Self.family($0.aircraft) }
        // A pilot flies one type at a time, cabin crew may fly several.
        families = Self.isCabin(seat) ? Set(flown) : Set(flown.suffix(1))
    }

    static func isCabin(_ position: String) -> Bool { position.hasPrefix("C") && !["CDB", "CPT"].contains(position) }

    static func family(_ aircraft: String) -> String {
        switch aircraft.uppercased() {
        case let a where a.hasPrefix("73") || a.hasPrefix("7M"): "737"
        case let a where a.hasPrefix("78"): "787"
        case let a where a.hasPrefix("E"): "Embraer"
        case let a where a.hasPrefix("AT"): "ATR"
        case let a: a
        }
    }

    func flights(_ all: [OpenFlight], for duty: Duty, now: Date) -> [OpenFlight] {
        all.filter { flight in
            flight.start >= max(duty.start, now) && flight.start <= duty.end.addingTimeInterval(Self.after) && (families.isEmpty || families.contains(Self.family(flight.aircraft)))
        }
        .sorted { ($0.start, $0.number) < ($1.start, $1.number) }
    }

    /// Pilots see pilots, cabin crew see cabin crew.
    func colleagues(_ crew: [Seat]) -> [Seat] { seat.isEmpty ? [] : crew.filter { Self.isCabin($0.mate.position) == isCabin } }
    func sameSeat(_ crew: [Seat]) -> [Seat] { crew.filter { $0.mate.role == seat } }
}

// MARK: Reading the reports of CrewAccess

enum ReportTable {
    /// The lines of a report's tables, each with its cells.
    static func rows(_ html: String) -> [[String]] {
        var text = html.replacingOccurrences(of: #"(?is)<(style|script)\b.*?</\1>"#, with: "", options: .regularExpression)
        for (old, new) in [(#"\s+"#, " "), (#"(?i)</t[dh]\s*>"#, "\t"), (#"(?i)</tr\s*>"#, "\n"), (#"(?i)<br\s*/?>"#, " "), ("<[^>]*>", "")] {
            text = text.replacingOccurrences(of: old, with: new, options: .regularExpression)
        }
        return WebPage.plain(text).components(separatedBy: "\n").map { $0.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .gmt
        f.dateFormat = "ddMMMyyyy HH:mm"
        return f
    }()

    /// Flight, Suffix, STD, Dep, Arr, STA, Carrier, A/C. Nothing if it is not a timetable.
    static func timetable(_ html: String) -> [OpenFlight]? {
        let rows = Self.rows(html)
        let flights = rows.compactMap { cells -> OpenFlight? in
            guard let n = cells.firstIndex(where: { clock.date(from: $0) != nil }), cells.count > n + 5,
                  let start = clock.date(from: cells[n]), let end = clock.date(from: cells[n + 3]),
                  let number = cells[..<n].first(where: { !$0.isEmpty }) else { return nil }
            return OpenFlight(number: number, carrier: cells[n + 4], from: cells[n + 1], to: cells[n + 2], start: start, end: end, aircraft: cells[n + 5])
        }
        return flights.isEmpty && !rows.contains { $0.contains { $0.hasPrefix("STD") } } ? nil : flights
    }

    /// "01 | CDB | SURNAME GIVEN, 7001". Who only travels on the flight comes under "Positioning" and is left out.
    static func crew(_ html: String) -> [Seat]? {
        let rows = Self.rows(html)
        guard rows.contains(where: { $0.contains { $0.localizedCaseInsensitiveContains("crew on") } }) else { return nil }
        var seats: [Seat] = []
        for cells in rows {
            if cells.contains(where: { $0.hasSuffix("Positioning") }) { break }
            let filled = cells.filter { !$0.isEmpty }
            guard filled.count >= 3, filled[0].wholeMatch(of: #/\d{1,2}/#) != nil,
                  let place = filled[1].wholeMatch(of: #/([A-Z]{2,4})\b(.*)/#), let who = filled[2].wholeMatch(of: #/(.+?),\s*(\d+)\b(.*)/#) else { continue }
            let extra = [String(place.2), String(who.3)] + filled[3...]
            let tag = extra.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ()[],-")) }.filter { !$0.isEmpty && !$0.contains("/") }.joined(separator: " ")
            let mate = Mate(id: String(who.2), first: "", last: String(who.1).capitalized, position: String(place.1))
            if !seats.contains(where: { $0.id == mate.id }) { seats.append(Seat(mate: mate, tag: tag)) }
        }
        return seats
    }
}

/// The form of one report: RAM's own number for it and the values it asks for.
struct ReportForm: Equatable, Sendable {
    struct Field: Equatable, Sendable { var name: String, label: String, type: String, value: String }

    var title: String
    var id: String
    var idIsNumber = false
    var fields: [Field]

    /// The list also holds the names of everybody at RAM. Only the forms are kept.
    static func read(_ json: [String: Any]) -> [ReportForm]? {
        (json["reportTemplates"] as? [[String: Any]])?.compactMap { form in
            guard let title = form["displayName"] as? String, let id = form["templateId"] else { return nil }
            let fields = (form["parameters"] as? [[String: Any]] ?? []).compactMap { field -> Field? in
                guard let name = field["name"] as? String else { return nil }
                return Field(name: name, label: (field["displayName"] as? String ?? name).lowercased(), type: field["type"] as? String ?? "", value: field["value"] as? String ?? "")
            }
            return ReportForm(title: title, id: "\(id)", idIsNumber: !(id is String), fields: fields)
        }
    }

    func filled(_ value: (String) -> String?) -> Data {
        let parameters = fields.map { ["name": $0.name, "value": value($0.label) ?? $0.value, "type": ["type": $0.type]] as [String: Any] }
        var number: Any = id
        if idIsNumber, let plain = Int(id) { number = plain }
        return (try? JSONSerialization.data(withJSONObject: ["templateId": number, "parameters": parameters, "persist": false, "unbound": false])) ?? Data()
    }
}

extension Portal {
    func timetable(_ forms: [ReportForm], from: Day, to: Day, at station: String, _ login: Login?) async throws -> [OpenFlight] {
        let html = try await report("Timetable", forms, login) { label in
            if label.hasPrefix("from") { return from.compact }
            if label.hasPrefix("to") { return to.compact }
            return label.contains("departure") ? station : nil
        }
        guard let flights = ReportTable.timetable(html) else { throw PortalError.unreadable }
        return flights
    }

    func crew(_ forms: [ReportForm], of flight: OpenFlight, _ login: Login?) async throws -> [Seat] {
        let html = try await report("Crew on flight", forms, login) { label in
            label.contains("flight") ? flight.number : label.contains("date") ? Day(flight.start, .gmt).compact : nil
        }
        guard let crew = ReportTable.crew(html) else { throw PortalError.unreadable }
        return crew
    }

    private func report(_ title: String, _ forms: [ReportForm], _ login: Login?, _ value: (String) -> String?) async throws -> String {
        guard let form = forms.first(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { throw PortalError.unreadable }
        return try await report(form.filled(value), login)
    }
}

private extension Day {
    /// "20270101", as the portal writes a day.
    var compact: String { name.replacingOccurrences(of: "-", with: "") }
}

// MARK: Keeping what was found

/// The flights a reserve could be called for. Kept in memory only: the names of colleagues are never written to a file.
@MainActor @Observable final class PossibleFlights {
    struct Look {
        var flights: [OpenFlight]
        var crews: [String: [Seat]] = [:]
        var at: Date
    }

    private(set) var looks: [String: Look] = [:]
    private(set) var problems: [String: PortalError] = [:]
    /// Where the last look stopped, for the message: 1 the forms, 2 the flights, 3 a crew.
    private(set) var step = 0
    @ObservationIgnored private var forms: [ReportForm] = []
    @ObservationIgnored private var round = 0

    static func key(_ duty: Duty) -> String { "\(duty.id) \(duty.start.timeIntervalSince1970) \(duty.end.timeIntervalSince1970)" }

    func clear() {
        (looks, problems, forms) = ([:], [:], [])
        round += 1
    }

    /// Asks for the flights, then for their crews one after the other. It stops when the page closes.
    func look(_ duty: Duty, _ reach: Reach, _ portal: Portal, _ login: Login) async {
        let key = Self.key(duty), round = self.round
        do {
            step = 1
            if Now.date.timeIntervalSince(looks[key]?.at ?? .distantPast) > 1800 {
                if forms.isEmpty {
                    let found = try await portal.reportForms(login)
                    guard round == self.round else { return }
                    forms = found
                }
                step = 2
                let last = Day(duty.end.addingTimeInterval(Reach.after), .gmt).next
                let station = duty.steps.first { !$0.from.isEmpty }?.from ?? "CMN"
                let flights = try await portal.timetable(forms, from: Day(duty.start, .gmt), to: last, at: station, login)
                guard round == self.round else { return }
                looks[key] = Look(flights: flights, at: Now.date)
            }
            problems[key] = nil
            step = 3
            guard !reach.seat.isEmpty else { return }
            for flight in reach.flights(looks[key]?.flights ?? [], for: duty, now: Now.date) where looks[key]?.crews[flight.id] == nil {
                let crew = try await portal.crew(forms, of: flight, login)
                guard round == self.round, !Task.isCancelled else { return }
                looks[key]?.crews[flight.id] = reach.colleagues(crew)
            }
        } catch {
            guard round == self.round, !Task.isCancelled else { return }
            problems[key] = error as? PortalError ?? .offline
        }
    }
}

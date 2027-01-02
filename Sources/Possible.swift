import Foundation
import Observation

/// A flight of RAM's timetable, which a reserve could be called for.
struct OpenFlight: Hashable, Identifiable, Codable {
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
struct Seat: Hashable, Identifiable, Codable {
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
    /// RAM names a crew, and nobody of it has your seat. Cabin crew share theirs, so for them this says nothing.
    func misses(_ crew: PossibleFlights.Crew) -> Bool { !isCabin && !seat.isEmpty && !crew.isUnknown && sameSeat(crew.seats).isEmpty }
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
struct ReportForm: Equatable, Sendable, Codable {
    struct Field: Equatable, Sendable, Codable { var name: String, label: String, type: String, value: String }

    var title: String
    var id: String
    var idIsNumber = false
    var fields: [Field]

    /// The list also holds the names of everybody at RAM. Only the two forms used here are kept.
    static func read(_ json: [String: Any]) -> [ReportForm]? {
        (json["reportTemplates"] as? [[String: Any]])?.compactMap { form in
            guard let title = form["displayName"] as? String, ["timetable", "crew on flight"].contains(title.lowercased()), let id = form["templateId"] else { return nil }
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

/// The flights a reserve could be called for and their crews. They are kept on the phone like the roster itself, so the last
/// results are there at once when the app opens again, and are deleted when the reserve is over. They never leave the phone.
@MainActor @Observable final class PossibleFlights {
    struct Crew: Codable {
        /// Pilots for a pilot, cabin crew for cabin crew.
        var seats: [Seat]
        /// RAM names nobody at all on this flight.
        var isUnknown: Bool
        var at: Date
    }

    struct Look {
        var flights: [OpenFlight]
        var crews: [String: Crew] = [:]
        var at: Date
        /// The last moment a flight of this reserve can leave.
        var until: Date
    }

    private struct Kept: Codable {
        /// The last two are not there in a file of the version before.
        struct List: Codable { var flights: [OpenFlight], at: Date, crews: [String: Crew]?, until: Date? }
        var forms: [ReportForm]
        var lists: [String: List]
    }

    private(set) var looks: [String: Look] = [:]
    private(set) var problems: [String: PortalError] = [:]
    /// How many requests are under way for a reserve, for the turning arrow.
    private(set) var busy: [String: Int] = [:]
    /// Where the last look stopped, for the message: 1 the forms, 2 the flights, 3 a crew.
    private(set) var step = 0
    @ObservationIgnored private var forms: [ReportForm] = []
    @ObservationIgnored private var loading: [String: Task<Void, Error>] = [:]
    @ObservationIgnored private var round = 0
    /// What was found before the app was opened is shown, and asked for again.
    private let opened: Date
    private let clock: () -> Date

    static let file = "possible.json"
    /// After this many seconds a list or a crew is asked for again. Until the answer comes, the old one stays on the screen.
    static let fresh: TimeInterval = 900
    /// As many crews at a time as a browser would ask for.
    static let atOnce = 6

    init(clock: @escaping () -> Date = { Now.date }) {
        self.clock = clock
        opened = clock()
        guard let kept: Kept = Disk.read(Self.file) else { return }
        forms = kept.forms
        looks = kept.lists.compactMapValues { list in
            guard let until = list.until, until > opened else { return nil }
            return Look(flights: list.flights, crews: list.crews ?? [:], at: list.at, until: until)
        }
        // The names of a reserve that is over do not stay on the phone.
        if looks.count < kept.lists.count { save() }
    }

    private func save() {
        let lists = looks.filter { $0.value.until > clock() }.mapValues { Kept.List(flights: $0.flights, at: $0.at, crews: $0.crews, until: $0.until) }
        Disk.save(Kept(forms: forms, lists: lists), Self.file)
    }

    private func isOld(_ at: Date?, after seconds: TimeInterval = PossibleFlights.fresh) -> Bool {
        guard let at else { return true }
        // Later than now: the clock of the phone was set back.
        let now = clock()
        return at < opened || at > now || now.timeIntervalSince(at) > seconds
    }

    static func key(_ duty: Duty) -> String { "\(duty.id) \(duty.start.timeIntervalSince1970) \(duty.end.timeIntervalSince1970)" }

    func clear() {
        loading.values.forEach { $0.cancel() }
        (looks, problems, forms, loading) = ([:], [:], [], [:])
        round += 1
        Disk.remove(Self.file)
    }

    /// Only the flights, ahead of time, so that the page opens with them. One request every few hours at most.
    func prepare(_ duty: Duty, _ portal: Portal, _ login: Login) async -> PortalError? {
        guard isOld(looks[Self.key(duty)]?.at, after: 6 * 3600) else { return nil }
        do { try await load(duty, portal, login); return nil } catch { return error as? PortalError }
    }

    /// The flights, then their crews. The crews stop when the page closes. What was found before stays until the new answer is there.
    /// With `again`, everything is asked for, however new it is.
    func look(_ duty: Duty, _ reach: Reach, _ portal: Portal, _ login: Login, again: Bool = false) async {
        let key = Self.key(duty), round = self.round
        do {
            if again || isOld(looks[key]?.at) { try await load(duty, portal, login) }
            guard round == self.round, !Task.isCancelled else { return }
            step = 3
            if !reach.seat.isEmpty { try await crews(key, duty, reach, portal, login, again) }
            guard round == self.round, !Task.isCancelled else { return }
            problems[key] = nil
        } catch {
            guard round == self.round, !Task.isCancelled else { return }
            problems[key] = error as? PortalError ?? .offline
        }
    }

    /// The page and the look ahead share one request.
    private func load(_ duty: Duty, _ portal: Portal, _ login: Login) async throws {
        let key = Self.key(duty)
        if let running = loading[key] { return try await running.value }
        let task = Task { try await self.timetable(key, duty, portal, login) }
        loading[key] = task
        busy[key, default: 0] += 1
        defer {
            busy[key, default: 1] -= 1
            if loading[key] == task { loading[key] = nil }
        }
        try await task.value
    }

    private func timetable(_ key: String, _ duty: Duty, _ portal: Portal, _ login: Login) async throws {
        let round = self.round
        func ask() async throws -> [OpenFlight] {
            step = 2
            let last = Day(duty.end.addingTimeInterval(Reach.after), .gmt), station = duty.steps.first { !$0.from.isEmpty }?.from ?? "CMN"
            return try await portal.timetable(forms, from: Day(duty.start, .gmt), to: last, at: station, login)
        }
        func askForForms() async throws {
            step = 1
            let found = try await portal.reportForms(login)
            guard round == self.round else { throw CancellationError() }
            forms = found
        }
        var flights: [OpenFlight]
        if forms.isEmpty {
            try await askForForms()
            flights = try await ask()
        } else {
            // RAM may have changed its forms since they were kept.
            do { flights = try await ask() } catch PortalError.unreadable {
                try await askForForms()
                flights = try await ask()
            }
        }
        guard round == self.round else { throw CancellationError() }
        let there = Set(flights.map(\.id)), crews = (looks[key]?.crews ?? [:]).filter { there.contains($0.key) }
        looks[key] = Look(flights: flights, crews: crews, at: clock(), until: duty.end.addingTimeInterval(Reach.after))
        save()
    }

    private func crews(_ key: String, _ duty: Duty, _ reach: Reach, _ portal: Portal, _ login: Login, _ again: Bool) async throws {
        let round = self.round
        let known = looks[key]?.crews ?? [:]
        var left = ArraySlice(reach.flights(looks[key]?.flights ?? [], for: duty, now: clock()).filter { again || isOld(known[$0.id]?.at) })
        func keep(_ found: [String: [Seat]]) {
            guard round == self.round, var look = looks[key] else { return }
            for (id, crew) in found { look.crews[id] = Crew(seats: reach.colleagues(crew), isUnknown: crew.isEmpty, at: clock()) }
            looks[key] = look
            save()
        }
        guard let first = left.popFirst() else { return }
        busy[key, default: 0] += 1
        defer { busy[key, default: 1] -= 1 }
        if self.forms.isEmpty { self.forms = try await portal.reportForms(login) }
        let forms = self.forms
        var problem: PortalError?, found: [String: [Seat]] = [:], running = 0
        // The first one goes alone: if the session has closed, it signs in again. The others never send the password.
        do { found[first.id] = try await portal.crew(forms, of: first, login) } catch PortalError.unreadable { problem = .unreadable }
        keep(found)
        found = [:]
        await withTaskGroup(of: (String, Result<[Seat], Error>).self) { group in
            while true {
                while running < Self.atOnce, !Task.isCancelled, let flight = left.popFirst() {
                    running += 1
                    group.addTask {
                        do { return (flight.id, .success(try await portal.crew(forms, of: flight, nil))) } catch { return (flight.id, .failure(error)) }
                    }
                }
                guard let (id, answer) = await group.next() else { break }
                running -= 1
                switch answer {
                case .success(let crew): found[id] = crew
                case .failure(let error):
                    problem = error as? PortalError ?? .offline
                    // Without an answer there is no point in asking for the rest.
                    if problem != .unreadable { left = [] }
                }
                // A few at a time, so the page is not drawn again for every single crew.
                if found.count >= Self.atOnce { keep(found); found = [:] }
            }
        }
        keep(found)
        if let problem { throw problem }
    }
}

import Foundation

/// A colleague on a flight.
struct Mate: Codable, Hashable, Identifiable {
    var id: String
    var first: String
    var last: String
    var position: String

    var name: String { "\(first) \(last)".trimmingCharacters(in: .whitespaces) }
    var isPilot: Bool { ["CDB", "OPL", "FO", "EP"].contains(position) }

    var role: String {
        switch position {
        // EP is a pilot in training, in the seat of an FO.
        case "OPL", "EP": "FO"
        case "EF": "Examiner"
        case "DH": "Passenger"
        default: position
        }
    }
}

/// One line of a duty: a flight, a layover, a report time...
struct Step: Codable, Hashable {
    enum Kind: String, Codable { case report, flight, layover, debrief, ground, transport }

    var kind: Kind
    var from = ""
    var to = ""
    var start: Date
    var end: Date
    /// The same flight keeps the same key when its times change.
    var key = ""
    var number = ""
    var aircraft = ""
    var tail = ""
    var status = ""
    var block = 0
    var cancelled = false
    var passenger = false
    var crew: [Mate] = []
    var hotel = ""
    var label = ""
    /// Who instructs and who is trained, by matricule. Not there in a roster saved by an older version of the app.
    var tags: [String: String]?

    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    /// How much of it is behind, from 0 to 1, by its times. Nothing before and after.
    func progress(_ now: Date) -> Double? { now > start && now < end ? now.timeIntervalSince(start) / end.timeIntervalSince(start) : nil }
}

struct Duty: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case flight, standby, training, medical, leave, off, other }

    var id: String
    var kind: Kind
    var title: String
    var code = ""
    var start: Date
    var end: Date
    var allDay = false
    var steps: [Step] = []
    /// RAM's own name for the trip, your position on it, and the words that explain the code.
    var trip = ""
    var role = ""
    var details = ""
    /// The people of a duty without a flight, such as a simulator or a reserve.
    var crew: [Mate] = []

    var flights: [Step] { steps.filter { $0.kind == .flight } }
    /// When to be at work: the briefing if there is one, or else the start of the duty.
    var report: Date { steps.first { $0.kind == .report }?.start ?? start }
    /// Where the duty takes you: the first layover, or else the first landing.
    var destination: String { steps.first { $0.kind == .layover }?.from ?? flights.first?.to ?? "" }
    /// Days to rest, not to work.
    var isFree: Bool { kind == .off || kind == .leave }
}

extension Duty {
    private enum CodingKeys: String, CodingKey { case id, kind, title, code, start, end, allDay, steps, trip, role, details, crew }

    /// A roster saved by an older version of the app lacks the newer values. It must open all the same, even offline.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ usual: T) throws -> T { try box.decodeIfPresent(T.self, forKey: key) ?? usual }
        self.init(id: try box.decode(String.self, forKey: .id), kind: try box.decode(Kind.self, forKey: .kind), title: try box.decode(String.self, forKey: .title),
                  code: try value(.code, ""), start: try box.decode(Date.self, forKey: .start), end: try box.decode(Date.self, forKey: .end), allDay: try value(.allDay, false),
                  steps: try value(.steps, []), trip: try value(.trip, ""), role: try value(.role, ""), details: try value(.details, ""), crew: try value(.crew, []))
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encode(kind, forKey: .kind)
        try box.encode(title, forKey: .title)
        try box.encode(code, forKey: .code)
        try box.encode(start, forKey: .start)
        try box.encode(end, forKey: .end)
        try box.encode(allDay, forKey: .allDay)
        try box.encode(steps, forKey: .steps)
        try box.encode(trip, forKey: .trip)
        try box.encode(role, forKey: .role)
        try box.encode(details, forKey: .details)
        try box.encode(crew, forKey: .crew)
    }
}

struct Roster: Codable, Hashable {
    var crewId: String
    var duties: [Duty]
}

// MARK: Reading what CrewAccess sends

enum RosterError: Error { case notARoster }

extension Roster {
    /// Reads the crew portal's answer. An entry it cannot understand is left out, never the whole roster.
    init(portal data: Data) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entity = root["entity"] as? [String: Any],
              let list = entity["activities"] as? [[String: Any]] else { throw RosterError.notARoster }
        crewId = text(entity["crewId"])
        var used: [String: Int] = [:]
        duties = list.compactMap { Duty($0) }.sorted { $0.start < $1.start }.map { duty in
            // Two duties with the same code on one day still need different names.
            var duty = duty
            used[duty.id, default: 0] += 1
            if let n = used[duty.id], n > 1 { duty.id += "#\(n)" }
            return duty
        }
    }
}

private func text(_ value: Any?) -> String {
    switch value {
    case let s as String: s.trimmingCharacters(in: .whitespacesAndNewlines)
    case let n as NSNumber: n.stringValue
    default: ""
    }
}

private let dateReaders: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX", "yyyy-MM-dd'T'HH:mmXXX"].map {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .gmt
    f.dateFormat = $0
    return f
}

func portalDate(_ value: Any?) -> Date? {
    guard let s = value as? String else { return nil }
    return dateReaders.lazy.compactMap { $0.date(from: s) }.first
}

private func times(_ json: [String: Any]) -> (start: Date, end: Date)? {
    guard let start = portalDate(json["startTime"]) else { return nil }
    let minutes = (json["durationMinutes"] ?? json["duration"]) as? Double ?? 0
    return (start, max(start, portalDate(json["endTime"]) ?? start.addingTimeInterval(minutes * 60)))
}

private func people(_ json: [String: Any]) -> [Mate] { (json["assignedCrew"] as? [[String: Any]] ?? []).map(person) }

/// "I" instructs, "T", "S" and "CL" are trained. RAM's other tags, such as a flight a colleague asked for, stay private.
private func trainingTags(_ json: [String: Any]) -> [String: String]? {
    var found: [String: String] = [:]
    for tag in json["trainingTags"] as? [[String: Any]] ?? [] {
        guard let word = ["I": "Instructor", "T": "Trainee", "S": "Trainee", "CL": "Trainee"][text(tag["id"]).uppercased()] else { continue }
        for id in (tag["crewIds"] as? [Any] ?? []).map(text) where !id.isEmpty { found[id] = word }
    }
    return found.isEmpty ? nil : found
}

private func person(_ json: [String: Any]) -> Mate {
    let position = json["position"]
    return Mate(id: text(json["crewId"]), first: text(json["givenNames"]).capitalized, last: text(json["surname"]).capitalized,
                position: (text((position as? [String: Any])?["id"] ?? position)).uppercased())
}

/// Everybody named anywhere in a duty, once each: for a reserve or a simulator the names may sit in another list than a flight's crew.
private func everyone(in json: Any) -> [Mate] {
    func search(_ value: Any) -> [Mate] {
        if let list = value as? [Any] { return list.flatMap(search) }
        guard let part = value as? [String: Any] else { return [] }
        if !text(part["surname"]).isEmpty { return [person(part)] }
        return part.keys.sorted().flatMap { search(part[$0]!) }
    }
    return search(json).reduce(into: []) { found, mate in
        guard let n = found.firstIndex(where: { mate.id.isEmpty ? $0.name == mate.name : $0.id == mate.id }) else { return found.append(mate) }
        if found[n].position.isEmpty { found[n].position = mate.position }
    }
}

private extension Duty {
    init?(_ json: [String: Any]) {
        guard let span = times(json) ?? Duty.span(of: json) else { return nil }
        let parts = json["activities"] as? [[String: Any]] ?? []
        steps = parts.compactMap { Step($0) }.sorted { $0.start < $1.start }
        start = steps.first?.start ?? span.start
        end = steps.map(\.end).max() ?? span.end

        let codes = ([json] + parts).compactMap { $0["activityCode"] as? [String: Any] }
        code = text(codes.first?["id"]).uppercased()
        let description = text(codes.first?["description"])
        let name = json["key"] as? [String: Any]
        (trip, role, details) = (text(name?["name"]), text(name?["role"]).uppercased(), description)
        let groups = codes.map { text($0["group"]).uppercased() }
        let trains = ([json] + parts).contains { $0["isTraining"] as? Bool == true }
        let waits = parts.contains { $0["isStandby"] as? Bool == true }

        if steps.contains(where: { $0.kind == .flight }) {
            kind = .flight
        } else if waits || code.wholeMatch(of: #/RV\d*/#) != nil {
            kind = .standby
        } else if ["CM", "V1", "VMM"].contains(code) {
            kind = .medical
        } else if ["CA", "CE", "CRE"].contains(code) {
            kind = .leave
        } else if code == "OFF" {
            kind = .off
        } else if trains || code == "SIM" || groups.contains(where: { ["SIM", "TRN", "GTR"].contains($0) }) {
            kind = .training
        } else {
            kind = .other
        }

        switch kind {
        case .flight:
            let stops = steps.filter { $0.kind == .flight }
            title = ([stops.first?.from ?? ""] + stops.map(\.to)).joined(separator: " → ")
        case .standby: title = code.count > 2 ? "Reserve \(code.dropFirst(2))" : "Reserve"
        case .medical: title = ["CM": "Medical rest", "V1": "Pre-medical test"][code] ?? "Medical test"
        case .leave: title = "Leave"
        case .off: title = "Day off"
        case .training where code == "SIM" || groups.contains("SIM"): title = "Simulator"
        case .training: title = description.isEmpty ? "Training" : description.sentence
        case .other: title = description.isEmpty ? (code.isEmpty ? "Duty" : code) : description.sentence
        }

        if kind != .flight { crew = everyone(in: json) }

        allDay = steps.isEmpty && (json["isWholeDayActivity"] as? Bool == true || end.timeIntervalSince(start) >= 1439 * 60)
        let first = steps.first { $0.kind == .flight }
        id = first?.key ?? "\(code.isEmpty ? title : code)-\(Day(start, .gmt).name)"
    }

    static func span(of json: [String: Any]) -> (start: Date, end: Date)? {
        let all = (json["activities"] as? [[String: Any]] ?? []).compactMap(times)
        guard let start = all.map(\.start).min(), let end = all.map(\.end).max() else { return nil }
        return (start, end)
    }
}

private extension Step {
    init?(_ json: [String: Any]) {
        guard let span = times(json) else { return nil }
        let kinds: [String: Kind] = ["briefing": .report, "flight-leg": .flight, "layover": .layover, "debriefing": .debrief, "ground-transport": .transport]
        self.init(kind: kinds[text(json["type"])] ?? .ground, from: text(json["startStation"]), to: text(json["endStation"]), start: span.start, end: span.end)
        status = text(json["statusLabel"])
        cancelled = json["isCancelled"] as? Bool ?? false

        let role = json["role"] as? [String: Any]
        passenger = role?["isPassive"] as? Bool == true || text(role?["id"]) == "DH"
        crew = people(json)
        tags = trainingTags(json)
        if let place = json["hotel"] as? [String: Any] {
            // "CREW HOTEL PARIS" reads better as "Crew Hotel Paris". A name with small letters stays as RAM wrote it.
            hotel = text(place["name"])
            if hotel == hotel.uppercased() { hotel = hotel.capitalized }
        }
        if let activity = json["activityCode"] as? [String: Any] { label = text(activity["description"]).sentence }

        if kind == .flight {
            number = "\(text(json["carrier"])) \(text(json["flightNumber"]))".trimmingCharacters(in: .whitespaces)
            aircraft = text(json["aircraftType"])
            tail = text(json["tail"])
            block = json["blockTimeMinutes"] as? Int ?? minutes
            // The day the flight belongs to stays the same when it is late, even past midnight.
            let day = text(json["dor"])
            key = "\(number)-\(day.isEmpty ? Day(portalDate(json["scheduledStartTime"]) ?? start, .gmt).name : day)-\(from)"
        }
    }
}

extension String {
    /// "FULL FLIGHT" becomes "Full flight".
    var sentence: String { prefix(1).uppercased() + dropFirst().lowercased() }
}

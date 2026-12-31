import Foundation

/// The small online service in service/worker.js. It passes locked cards between the phones of one crew and cannot read them.
struct CrewService {
    struct Left: Codable, Hashable {
        var slot: String
        /// Seconds. The service erases the card then.
        var until: Int
        var box: String
    }
    struct Keep: Codable { var owner: String; var cards: [Left] }
    struct Look: Codable { var slots: [String] }
    struct Found: Codable { var cards: [String: [String]] }

    /// Sends one job, "keep" or "look", and gives back the answer.
    let send: (_ job: String, _ body: Data) async throws -> Data

    /// Puts these cards in place of all this phone left before. None: everything is removed.
    func keep(_ owner: String, _ cards: [Left]) async throws {
        _ = try await send("keep", JSONEncoder().encode(Keep(owner: owner, cards: cards)))
    }

    func look(_ slots: [String]) async throws -> [String: [String]] {
        try JSONDecoder().decode(Found.self, from: await send("look", JSONEncoder().encode(Look(slots: slots)))).cards
    }

    // MARK: Where it is

    /// Nothing without an address in project.yml. The app then offers no card, and numbers are only added by hand.
    static var current: CrewService? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "pretendCrew") { return PretendCrew.shared.service }
        // The made-up roster of the tests must never reach the real service.
        if UserDefaults.standard.string(forKey: "rosterURL") != nil { return nil }
        #endif
        guard let address else { return nil }
        return CrewService { job, body in
            var request = URLRequest(url: address.appending(path: job), timeoutInterval: 20)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let (data, answer) = try await session.data(for: request)
            guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
    }

    /// Where a colleague can get the app. Without it there is nothing to invite to.
    static let invitation = web("InvitationAddress")
    private static let address = web("CrewServiceAddress")
    private static let session = URLSession(configuration: .ephemeral)

    private static func web(_ name: String) -> URL? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: name) as? String, let url = URL(string: text), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }
}

#if DEBUG
/// The service of the tests, in memory, with the same answers as service/worker.js.
actor PretendCrew {
    static let shared = PretendCrew()
    private var kept: [String: [CrewService.Left]] = [:]
    private var isDown = false
    private(set) var calls = 0

    nonisolated var service: CrewService { CrewService { try await self.answer($0, $1) } }

    func answer(_ job: String, _ body: Data) throws -> Data {
        calls += 1
        guard !isDown else { throw URLError(.notConnectedToInternet) }
        if job == "keep" {
            let new = try JSONDecoder().decode(CrewService.Keep.self, from: body)
            kept[new.owner] = new.cards.isEmpty ? nil : new.cards
            return Data("{}".utf8)
        }
        let slots = Set(try JSONDecoder().decode(CrewService.Look.self, from: body).slots)
        var found: [String: [String]] = [:]
        for card in kept.values.joined() where slots.contains(card.slot) { found[card.slot, default: []].append(card.box) }
        return try JSONEncoder().encode(CrewService.Found(cards: found))
    }

    func down(_ yes: Bool) { isDown = yes }
    var all: [CrewService.Left] { kept.values.flatMap { $0 } }

    /// "-pretendCards 7001=+212600000002,7002=+212600000003" gives these made-up colleagues a card on every shift.
    func fill(_ locks: [CrewLock]) {
        for one in (UserDefaults.standard.string(forKey: "pretendCards") ?? "").split(separator: ",") {
            let parts = one.split(separator: "=").map { String($0) }
            guard parts.count == 2, let phone = PhoneNumber(parts[1]) else { continue }
            let card = ContactCard(crew: parts[0], phone: phone, email: "crew\(parts[0])@example.com", whatsApp: true, made: 1)
            kept[parts[0]] = locks.compactMap { lock in (try? lock.seal(card)).map { CrewService.Left(slot: lock.slot, until: Int.max, box: $0) } }
        }
    }
}
#endif

import Foundation
import Observation

/// The phone numbers of the crew: yours, those your colleagues share with you, and those you added yourself.
@MainActor @Observable final class CrewBook {
    struct Mine: Codable, Equatable { var card: ContactCard; var shares: Bool }
    struct Shared: Codable, Equatable {
        var card: ContactCard
        /// A day after the last duty together that the app knows.
        var until: Date
        /// A day after the first one. From then on the number is kept, as you have flown together.
        var first: Date?

        func isKept(_ now: Date) -> Bool { (first ?? until) <= now && until > now.addingTimeInterval(-400 * 86400) }
    }

    /// Your card, or what is left of it after you deleted it: when that was, without the number. Your other devices need to know.
    private(set) var own: Mine?
    var mine: Mine? { own?.card.phone == nil ? nil : own }
    /// The service has answered since you signed in, so a card from your other device would be here.
    private(set) var hasLooked: Bool
    /// By crew number. Kept on the phone, so they are there without a connection.
    private(set) var shared: [String: Shared]
    private(set) var added: [String: PhoneNumber]
    /// Your last choice has not reached the service yet.
    private(set) var waits = false

    /// What was sent last, and what the next look needs.
    private struct Notes: Codable {
        /// This phone's secret. Only with it can its cards be changed or removed.
        var owner = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        var sent: Sent?
        /// Cards may be out there, also after a call that seemed to fail.
        var isOut = false
        /// A card of yours was found in the service, perhaps from your other device.
        var isElsewhere: Bool?
        var looked: [String] = []
        var lookedAt = Date.distantPast
        var locks: [String: CrewLock] = [:]
    }
    private struct Sent: Codable, Equatable { var card: ContactCard; var slots: [String: Int] }

    @ObservationIgnored private var notes: Notes
    /// Secrets of cards still to be removed, left by someone who signed out without a connection.
    @ObservationIgnored private var leftBehind: [String]
    @ObservationIgnored private var latest: (roster: Roster?, now: Date) = (nil, .distantPast)
    @ObservationIgnored private var isBusy = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var hurry = false
    /// Changes when everything is cleared. An answer that arrives after that is thrown away.
    @ObservationIgnored private var life = 0
    @ObservationIgnored private let reach: () -> CrewService?
    @ObservationIgnored private let files: String

    init(files: String = "crew", service: @escaping () -> CrewService? = { CrewService.current }) {
        self.files = files
        reach = service
        own = Disk.read(files + "-mine.json")
        shared = Disk.read(files + "-shared.json") ?? [:]
        added = Disk.read(files + "-added.json") ?? [:]
        let notes = Disk.read(files + "-notes.json") ?? Notes()
        hasLooked = notes.lookedAt > .distantPast
        self.notes = notes
        leftBehind = Disk.read(files + "-left.json") ?? []
    }

    // MARK: Numbers of colleagues

    /// What a colleague shares with you. It stays after the flight, as long as the flight itself in "Flying with".
    func card(of mate: Mate) -> ContactCard? { shared[mate.id]?.card }

    func hasNumber(_ mate: Mate) -> Bool { added[mate.id] != nil || card(of: mate) != nil }

    func add(_ phone: PhoneNumber?, for mate: Mate) {
        guard !mate.id.isEmpty else { return }
        added[mate.id] = phone
        Disk.save(added, files + "-added.json")
    }

    // MARK: Your own card

    func keep(_ card: ContactCard, shares: Bool) {
        var card = card
        // Newer than the one before, also if the clock of the other device runs ahead.
        card.made = max(card.made, (own?.card.made ?? 0) + 1)
        set(Mine(card: card, shares: shares))
    }

    func removeMine(now: Date = Now.date) {
        guard let own else { return }
        // Never shared: nobody needs to hear of it.
        guard notes.isOut || notes.isElsewhere == true else { return set(nil) }
        keep(ContactCard(crew: own.card.crew, phone: nil, email: "", whatsApp: false, made: Int(now.timeIntervalSince1970), deleted: true), shares: false)
    }

    private func set(_ new: Mine?) {
        own = new
        if let new { Disk.save(new, files + "-mine.json") } else { Disk.remove(files + "-mine.json") }
    }

    /// What lies in the service. After sharing ended: that it did, without the number, as your other device could still share it.
    private var outside: ContactCard? {
        guard let own else { return nil }
        if own.shares { return own.card }
        guard notes.isOut || notes.isElsewhere == true else { return nil }
        return ContactCard(crew: own.card.crew, phone: nil, email: "", whatsApp: false, made: own.card.made, deleted: own.card.deleted)
    }

    /// Something newer from your other device.
    private func take(_ card: ContactCard) {
        if card.phone == nil, card.deleted != true, var old = mine {
            // Only turned off there. The number stays on this device, like on the other one.
            (old.card.made, old.shares) = (card.made, false)
            set(old)
        } else {
            set(Mine(card: card, shares: card.phone != nil))
        }
    }

    /// Someone signed out. Their cards are taken back from the crew too, now or at the next connection.
    func clear() {
        life += 1
        if notes.isOut { leftBehind.append(notes.owner) }
        (own, shared, added, waits, hasLooked, notes) = (nil, [:], [:], false, false, Notes())
        for name in ["mine", "shared", "added", "notes"] { Disk.remove("\(files)-\(name).json") }
        Disk.save(leftBehind, files + "-left.json")
    }

    // MARK: Passing the cards

    /// Sends your card if it or the roster changed, and looks for those of the crew, at most every 15 minutes unless `byHand`.
    func sync(_ roster: Roster?, now: Date = Now.date, byHand: Bool = false) async {
        latest = (roster, now)
        if byHand { hurry = true }
        // One at a time, or an old card could arrive after a new one.
        guard !isBusy else { again = true; return }
        isBusy = true
        defer { isBusy = false }
        repeat {
            again = false
            await pass()
        } while again
    }

    private func pass() async {
        guard let service = reach() else { return }
        for owner in leftBehind {
            guard (try? await service.keep(owner, [])) != nil else { break }
            leftBehind.removeAll { $0 == owner }
            Disk.save(leftBehind, files + "-left.json")
        }
        guard let roster = latest.roster else { return }
        let now = latest.now, life = life, shifts = Array(Shift.all(roster, now: now).prefix(150))

        let missing = shifts.map(\.words).filter { notes.locks[$0] == nil }
        // Slow on purpose, so not where the screen is drawn.
        let made = await Task.detached(priority: .utility) { missing.map { (words: $0, lock: CrewLock(words: $0)) } }.value
        guard life == self.life else { return }
        for one in made { notes.locks[one.words] = one.lock }
        let words = Set(shifts.map(\.words))
        notes.locks = notes.locks.filter { words.contains($0.key) }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "pretendCrew") { await PretendCrew.shared.fill(Array(notes.locks.values)) }
        #endif

        await send(shifts, service)
        guard life == self.life else { return }
        await look(shifts, roster.crewId, now, service)
        if life == self.life { Disk.save(notes, files + "-notes.json") }
    }

    private func send(_ shifts: [Shift], _ service: CrewService) async {
        var wanted: Sent?, cards: [CrewService.Left] = []
        if let card = outside {
            for shift in shifts {
                guard let lock = notes.locks[shift.words], let box = try? lock.seal(card) else { continue }
                cards.append(CrewService.Left(slot: lock.slot, until: Int(shift.until.timeIntervalSince1970), box: box))
            }
            if !cards.isEmpty { wanted = Sent(card: card, slots: Dictionary(cards.map { ($0.slot, $0.until) }) { max($0, $1) }) }
        }
        guard wanted != notes.sent || (wanted == nil && notes.isOut) else { waits = false; return }
        // Noted before it leaves: the answer can get lost although the cards arrived.
        (notes.sent, notes.isOut) = (nil, true)
        Disk.save(notes, files + "-notes.json")
        let life = life
        let done = (try? await service.keep(notes.owner, cards)) != nil
        guard life == self.life else { return }
        if done { (notes.sent, notes.isOut) = (wanted, wanted != nil) }
        waits = !done
    }

    private func look(_ shifts: [Shift], _ me: String, _ now: Date, _ service: CrewService) async {
        let slots = shifts.compactMap { notes.locks[$0.words]?.slot }.sorted()
        let byHand = hurry
        guard byHand || slots != notes.looked || abs(now.timeIntervalSince(notes.lookedAt)) > 15 * 60 else { return }
        let life = life
        // Before the call: a refresh by hand that comes while it runs asks for another one.
        hurry = false
        var found: [String: [String]] = [:]
        if !slots.isEmpty {
            guard let answer = try? await service.look(slots) else {
                if byHand { hurry = true }
                return
            }
            found = answer
        }
        guard life == self.life else { return }
        var new: [String: Shared] = [:]
        for shift in shifts {
            guard let lock = notes.locks[shift.words] else { continue }
            for box in found[lock.slot] ?? [] {
                // Only for a person who is on this very duty.
                guard let card = lock.open(box), shift.others.contains(card.crew) else { continue }
                guard let old = new[card.crew] else { new[card.crew] = Shared(card: card, until: shift.until, first: shift.until); continue }
                new[card.crew] = Shared(card: old.card.made > card.made ? old.card : card, until: max(old.until, shift.until), first: min(old.first ?? old.until, shift.until))
            }
        }
        // The newest card of a person can also say that they stopped sharing.
        let ended = new.filter { $0.value.card.phone == nil }
        new = new.filter { $0.value.card.phone != nil }
        for (id, old) in shared {
            if var one = new[id] {
                one.first = min(one.first ?? one.until, old.first ?? old.until)
                new[id] = one
            } else if old.isKept(now), (ended[id]?.card.made ?? 0) < old.card.made {
                new[id] = old
            }
        }
        if new != shared {
            shared = new
            Disk.save(new, files + "-shared.json")
        }
        (notes.looked, notes.lookedAt) = (slots, now)
        if let card = yours(found, shifts, me, now) {
            if notes.isElsewhere != true {
                notes.isElsewhere = true
                again = true
            }
            if card.made > own?.card.made ?? 0 {
                take(card)
                // This device leaves it too, so it also reaches duties the other one does not know yet.
                again = true
            }
        }
        if !hasLooked { hasLooked = true }
    }

    /// The newest card in your own name, from your other device or from before the app was installed again. It counts only if it
    /// lies under more than half of your shifts. Your devices know them all. A colleague knows those you share, and could
    /// otherwise write a number for you.
    private func yours(_ found: [String: [String]], _ shifts: [Shift], _ me: String, _ now: Date) -> ContactCard? {
        var places: [ContactCard: Int] = [:]
        for shift in shifts {
            guard let lock = notes.locks[shift.words] else { continue }
            for card in Set((found[lock.slot] ?? []).compactMap { lock.open($0) }) where card.crew == me { places[card, default: 0] += 1 }
        }
        let tomorrow = Int(now.timeIntervalSince1970) + 86400
        return places.filter { $0.value * 2 > shifts.count && $0.key.made < tomorrow }.keys.max { $0.made < $1.made }
    }
}

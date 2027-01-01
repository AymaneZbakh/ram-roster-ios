import CommonCrypto
import CryptoKit
import Foundation

/// A phone number in its international form, such as +212600000001. One typed the Moroccan way, 06 00 00 00 01, gets its +212.
struct PhoneNumber: Codable, Hashable {
    let full: String

    static let help = "This number is not complete. Write it like 06 00 00 00 00 or +212 6 00 00 00 00."

    init?(_ typed: String) {
        guard !typed.contains(where: { $0.isLetter }) else { return nil }
        let text = typed.replacingOccurrences(of: "(0)", with: "")
        // A number copied from iOS has invisible signs before its +.
        let international = text.first { $0 == "+" || $0.isNumber } == "+"
        var digits = text.compactMap { $0.wholeNumberValue }.filter { $0 < 10 }.map { String($0) }.joined()
        if !international {
            if digits.hasPrefix("00") {
                digits.removeFirst(2)
            } else if digits.count == 10, digits.hasPrefix("0") {
                digits = "212" + String(digits.dropFirst())
            } else if digits.count == 9, ["5", "6", "7", "8"].contains(digits.prefix(1)) {
                digits = "212" + digits
            } else if digits.count != 12 || !digits.hasPrefix("212") {
                return nil
            }
        }
        // +212 06 00 00 00 01 is a common slip.
        if digits.count == 13, digits.hasPrefix("2120") { digits = "212" + String(digits.dropFirst(4)) }
        guard (8...15).contains(digits.count), !digits.hasPrefix("0"), !digits.hasPrefix("212") || digits.count == 12 else { return nil }
        full = "+" + digits
    }

    /// Checked again when it comes from another phone: only a number can become a link to call.
    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        guard let number = PhoneNumber(try box.decode(String.self)) else { throw DecodingError.dataCorruptedError(in: box, debugDescription: "Not a phone number") }
        self = number
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(full)
    }

    /// +212 6 00 00 00 01. Other countries group their digits in other ways, so theirs stay together.
    var shown: String {
        let digits = String(full.dropFirst())
        for code in ["212", "33"] where digits.hasPrefix(code) && digits.count == code.count + 9 {
            let rest = Array(digits.dropFirst(code.count))
            let pairs = [1, 3, 5, 7].map { String([rest[$0], rest[$0 + 1]]) }
            return (["+" + code, String(rest[0])] + pairs).joined(separator: " ")
        }
        return full
    }

    var call: URL { URL(string: "tel:" + full)! }
    var message: URL { URL(string: "sms:" + full)! }
    var whatsApp: URL { URL(string: "https://wa.me/" + String(full.dropFirst()))! }
}

/// What a person gives to the crew.
struct ContactCard: Codable, Hashable {
    /// The crew number, to find the person in the crew list.
    var crew: String
    /// None: no longer shared. The crew and the person's other devices learn that from it.
    var phone: PhoneNumber?
    var email: String
    var whatsApp: Bool
    /// When it was filled in, in seconds. The newest one counts.
    var made: Int
    /// Deleted, not only turned off.
    var deleted: Bool?

    static func isEmail(_ text: String) -> Bool { text.wholeMatch(of: #/[^\s@:?&,;]+@[^\s@:?&,;]+\.[^\s@:?&,;]+/#) != nil }
}

/// The people on one flight, or on a duty without one, and until when their numbers are of use.
struct Shift: Hashable {
    /// The same on the phone of everybody on it: the flight and its whole crew list.
    var words: String
    /// The crew numbers of the others.
    var others: Set<String>
    var until: Date

    static func all(_ roster: Roster, now: Date) -> [Shift] {
        var found: [String: Shift] = [:]
        for duty in roster.duties {
            let until = duty.end.addingTimeInterval(86400)
            guard until > now, duty.start < now.addingTimeInterval(31 * 86400) else { continue }
            var groups = duty.flights.filter { !$0.cancelled }.map { (name: $0.key, crew: $0.crew) }
            // An instructor's session can have another code than yours, so only the day counts.
            if duty.flights.isEmpty { groups = [(name: Day(duty.start, .gmt).name, crew: duty.crew)] }
            for group in groups {
                let numbers = Set(group.crew.map(\.id))
                guard numbers.count > 1, numbers.contains(roster.crewId), !numbers.contains("") else { continue }
                let people = Set(group.crew.map { "\($0.id) \(letters($0.last)) \(letters($0.first))" }).sorted()
                let words = group.name + "|" + people.joined(separator: ",")
                found[words] = Shift(words: words, others: numbers.subtracting([roster.crewId]), until: until)
            }
        }
        return found.values.sorted { $0.words < $1.words }
    }

    private static func letters(_ name: String) -> String {
        name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")).uppercased().filter { $0.isASCII && $0.isLetter }
    }
}

/// The lock of one shift. Every phone on it works out the same one from the crew list. The service sees the slot, never the key.
/// Working it out is slow on purpose, so that nobody can try many crew lists. service/test.mjs does the same a second time.
struct CrewLock: Codable, Hashable {
    let slot: String
    let key: Data
    private static let length = 512

    init(words: String) {
        let salt = Array("Roster crew card 1".utf8)
        var master = [UInt8](repeating: 0, count: 32)
        let done = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), words, words.utf8.count, salt, salt.count,
                                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &master, 32)
        // Without this, a failure would lock every card with the same key.
        precondition(Int(done) == kCCSuccess, "No lock")
        let start = SymmetricKey(data: master)
        slot = Data(HMAC<SHA256>.authenticationCode(for: Data("slot".utf8), using: start)).map { String(format: "%02x", $0) }.joined()
        key = Data(HMAC<SHA256>.authenticationCode(for: Data("key".utf8), using: start))
    }

    /// Filled up to one length, so its size says nothing about what is inside.
    func seal(_ card: ContactCard) throws -> String {
        var text = try JSONEncoder().encode(card)
        if text.count > Self.length {
            var short = card
            short.email = ""
            text = try JSONEncoder().encode(short)
        }
        text.append(Data(repeating: 32, count: max(0, Self.length - text.count)))
        guard let all = try AES.GCM.seal(text, using: SymmetricKey(data: key), authenticating: Data(slot.utf8)).combined else { throw CryptoKitError.incorrectParameterSize }
        return all.base64EncodedString()
    }

    func open(_ box: String) -> ContactCard? {
        guard let data = Data(base64Encoded: box), let sealed = try? AES.GCM.SealedBox(combined: data),
              let text = try? AES.GCM.open(sealed, using: SymmetricKey(data: key), authenticating: Data(slot.utf8)),
              var card = try? JSONDecoder().decode(ContactCard.self, from: text) else { return nil }
        if !ContactCard.isEmail(card.email) { card.email = "" }
        return card
    }
}

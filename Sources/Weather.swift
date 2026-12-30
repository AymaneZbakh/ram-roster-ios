import Foundation

/// The latest weather report of an airport, put into a few plain words. The report itself is always shown under them.
struct Metar: Equatable {
    var raw: String
    var time: Date?

    private func find(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) else { return nil }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: raw).map { String(raw[$0]) } ?? "" }
    }

    /// Everything after "TEMPO", "BECMG" or remarks is about later, or not about the weather now.
    private var present: Metar { Metar(raw: raw.components(separatedBy: " TEMPO").first!.components(separatedBy: " BECMG").first!.components(separatedBy: " RMK").first!) }

    var temperature: Int? {
        guard let found = present.find(#"\s(M?)(\d{2})/(M?\d{2})?(\s|$)"#), let value = Int(found[2]) else { return nil }
        return found[1] == "M" ? -value : value
    }

    var wind: String {
        guard let found = present.find(#"\s(\d{3}|VRB)(\d{2,3})(?:G(\d{2,3}))?(KT|MPS)"#), let speed = Int(found[2]) else { return "" }
        let unit = found[4] == "KT" ? "kt" : "m/s"
        if speed == 0 { return "calm" }
        let gusts = Int(found[3]).map { ", gusts \($0)" } ?? ""
        return "wind \(found[1] == "VRB" ? "variable" : found[1]) at \(speed) \(unit)\(gusts)"
    }

    /// In metres, only when it is worth saying.
    var visibility: String {
        guard let found = present.find(#"(?:KT|MPS|\dV\d{3})\s(\d{4})(?:NDV)?(\s|$)"#), let metres = Int(found[1]), metres < 5000 else { return "" }
        return "visibility \(metres.formatted(.number.locale(Locale(identifier: "en_US")))) m"
    }

    private static let kinds: [(code: String, word: String)] = [("TS", "thunderstorm"), ("FZ", "freezing rain"), ("SH", "showers"), ("SN", "snow"), ("RA", "rain"), ("DZ", "drizzle"), ("FG", "fog"), ("BR", "mist"),
                                                                ("SS", "sandstorm"), ("DS", "dust storm"), ("SA", "sand"), ("DU", "dust"), ("HZ", "haze"), ("FU", "smoke")]

    var sky: String {
        if let found = present.find(#"\s([+-]|VC)?((?:MI|BC|PR|DR|BL|SH|TS|FZ)?(?:DZ|RA|SN|SG|PL|GR|GS|BR|FG|FU|DU|SA|HZ|SS|DS|SQ|FC)+|TS)(?=\s|$)"#) {
            let word = found[2] == "FZFG" ? "freezing fog" : Self.kinds.first { found[2].contains($0.code) }?.word ?? found[2]
            return ["-": "light ", "+": "heavy ", "VC": "near the airport: "][found[1], default: ""] + word
        }
        if let found = present.find(#"\s(BKN|OVC|VV)(\d{3})"#), let height = Int(found[2]) { return "cloud at \((height * 100).formatted(.number.locale(Locale(identifier: "en_US")))) ft" }
        if present.find(#"\s(FEW|SCT)\d{3}"#) != nil { return "few clouds" }
        // An automatic station without a cloud sensor says nothing, and so does the app.
        return present.find(#"\s(CAVOK|NSC|SKC|NCD|CLR)(\s|$)"#) == nil ? "" : "clear"
    }

    /// "Mist, visibility 3,000 m, wind 240 at 4 kt"
    var summary: String { [sky, visibility, wind].filter { !$0.isEmpty }.joined(separator: ", ").firstUpper }
}

extension String {
    var firstUpper: String { prefix(1).uppercased() + dropFirst() }
}

/// Reads the public service of the US National Weather Service. Only airport codes are sent.
enum Weather {
    static func latest(_ icao: [String]) async -> [String: Metar] {
        #if DEBUG
        if let made = UserDefaults.standard.string(forKey: "metar") {
            return Dictionary(made.components(separatedBy: ";").map { (String($0.prefix(4)), Metar(raw: $0, time: Now.date.addingTimeInterval(-20 * 60))) }) { $1 }
        }
        #endif
        guard !icao.isEmpty, let url = URL(string: "https://aviationweather.gov/api/data/metar?format=json&ids=\(icao.joined(separator: ","))"),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return [:] }
        return read(data)
    }

    static func read(_ data: Data) -> [String: Metar] {
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return list.reduce(into: [:]) { found, item in
            guard let icao = item["icaoId"] as? String, let raw = item["rawOb"] as? String, found[icao] == nil else { return }
            found[icao] = Metar(raw: raw.replacingOccurrences(of: #"^(METAR|SPECI) "#, with: "", options: .regularExpression), time: (item["obsTime"] as? Double).map(Date.init(timeIntervalSince1970:)))
        }
    }
}

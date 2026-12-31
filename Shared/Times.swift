import Foundation

/// A calendar day, without a time or a time zone.
struct Day: Hashable, Comparable, Codable {
    var year: Int
    var month: Int
    var day: Int

    init(year: Int, month: Int, day: Int) { (self.year, self.month, self.day) = (year, month, day) }

    init(_ date: Date, _ zone: TimeZone) {
        self.init(number: Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86400).rounded(.down)))
    }

    /// Days are counted with plain numbers. A month on the screen asks for thousands of them, and Apple's Calendar is slow at that.
    private init(number: Int) {
        // From 1 March of the year 0, in spans of 400 years. The leap day then comes last in its year.
        let shifted: Int = number + 719_468, floor: Int = shifted >= 0 ? shifted : shifted - 146_096
        let era: Int = floor / 146_097, left: Int = shifted - era * 146_097
        let leaps: Int = left / 1460 - left / 36_524 + left / 146_096
        let years: Int = (left - leaps) / 365
        let rest: Int = left - 365 * years - years / 4 + years / 100
        let fromMarch: Int = (5 * rest + 2) / 153, month: Int = fromMarch < 10 ? fromMarch + 3 : fromMarch - 9
        let day: Int = rest - (153 * fromMarch + 2) / 5 + 1
        self.init(year: era * 400 + years + (month <= 2 ? 1 : 0), month: month, day: day)
    }

    /// Days since 1 January 1970.
    private var number: Int {
        let from: Int = month <= 2 ? year - 1 : year, floor: Int = from >= 0 ? from : from - 399
        let era: Int = floor / 400, years: Int = from - era * 400
        let fromMarch: Int = month > 2 ? month - 3 : month + 9
        let rest: Int = (153 * fromMarch + 2) / 5 + day - 1
        let inEra: Int = years * 365 + years / 4 - years / 100 + rest
        return era * 146_097 + inEra - 719_468
    }

    static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    /// Noon UTC, only to count and name days.
    var noon: Date { Date(timeIntervalSince1970: Double(number) * 86400 + 43200) }
    var name: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var next: Day { adding(1) }
    func adding(_ days: Int) -> Day { Day(number: number + days) }
    func days(to other: Day) -> Int { other.number - number }
    /// 0 for Monday to 6 for Sunday.
    var weekday: Int { ((number + 3) % 7 + 7) % 7 }
    /// The moment this day starts in a place.
    func start(_ zone: TimeZone) -> Date { Calendar.gregorian(zone).date(from: DateComponents(year: year, month: month, day: day))! }
}

struct Month: Hashable, Comparable, Codable {
    var year: Int
    var month: Int

    init(_ day: Day) { (year, month) = (day.year, day.month) }

    static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }

    var first: Day { Day(year: year, month: month, day: 1) }
    func adding(_ months: Int) -> Month {
        var copy = self
        let index = year * 12 + month - 1 + months
        (copy.year, copy.month) = (index / 12, index % 12 + 1)
        return copy
    }
    var days: [Day] { (0..<first.days(to: adding(1).first)).map(first.adding) }
}

extension Calendar {
    static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

extension TimeZone {
    /// Morocco went back to GMT all year on 20 September 2026. An iPhone that has not learned it yet still adds an hour.
    static let casablanca: TimeZone = {
        let zone = TimeZone(identifier: "Africa/Casablanca")!, after = Date(timeIntervalSince1970: 1_790_812_800)
        return zone.secondsFromGMT(for: after) == 0 ? zone : .gmt
    }()
}

/// Writes times and dates the same way everywhere in the app.
struct Times: Equatable {
    var zone: TimeZone

    init(utc: Bool) { zone = utc ? .gmt : .current }
    init(zone: TimeZone) { self.zone = zone }

    var isUTC: Bool { zone == .gmt }

    func day(_ date: Date) -> Day { Day(date, zone) }
    func time(_ date: Date) -> String { Self.write(date, "HH:mm", zone) }
    func span(_ start: Date, _ end: Date) -> String { "\(time(start)) to \(time(end))" }

    /// "Tue 15"
    static func short(_ day: Day) -> String { write(day.noon, "EEE d", .gmt) }
    /// "Tuesday 15"
    static func long(_ day: Day) -> String { write(day.noon, "EEEE d", .gmt) }
    /// "Tue 15 Dec"
    static func dated(_ day: Day) -> String { write(day.noon, "EEE d MMM", .gmt) }
    /// "15 Dec"
    static func brief(_ day: Day) -> String { write(day.noon, "d MMM", .gmt) }
    /// "15 December"
    static func full(_ day: Day) -> String { write(day.noon, "d MMMM", .gmt) }
    /// "Tuesday 15 December"
    static func named(_ day: Day) -> String { write(day.noon, "EEEE d MMMM", .gmt) }
    /// "December"
    static func name(_ month: Month) -> String { write(month.first.noon, "MMMM", .gmt) }
    /// "December 2026"
    static func title(_ month: Month) -> String { write(month.first.noon, "MMMM yyyy", .gmt) }
    /// "Dec 2026"
    static func brief(_ month: Month) -> String { write(month.first.noon, "MMM yyyy", .gmt) }

    private static let lock = NSLock()
    private static var writers: [String: DateFormatter] = [:]
    private static func write(_ date: Date, _ format: String, _ zone: TimeZone) -> String {
        lock.withLock {
            let id = format + zone.identifier
            if writers[id] == nil {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.calendar = .gregorian(zone)
                f.timeZone = zone
                f.dateFormat = format
                writers[id] = f
            }
            return writers[id]!.string(from: date)
        }
    }
}

/// Which clock a time on the phone's own clock belongs to: "Your phone's time (UTC+1), not UTC".
func phoneClock(at date: Date, _ zone: TimeZone = .current) -> String {
    let minutes = zone.secondsFromGMT(for: date) / 60
    if minutes == 0 { return "Your phone's time, now the same as UTC" }
    let rest = abs(minutes) % 60
    return "Your phone's time (UTC\(minutes < 0 ? "−" : "+")\(abs(minutes) / 60)\(rest == 0 ? "" : String(format: ":%02d", rest))), not UTC"
}

/// 185 minutes as "3:05".
func hm(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

/// How long until something: "in 42 min", "in 1 h 30 min", "in 14 h", "in 3 days". The widget, redrawn once an hour, asks for round hours.
func until(_ date: Date, from now: Date, exact: Bool = true) -> String {
    let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
    if minutes < 1 { return "now" }
    if minutes < 60 { return "in \(minutes) min" }
    if exact, minutes < 600, minutes % 60 > 0 { return "in \(minutes / 60) h \(minutes % 60) min" }
    // Up to 48 hours in hours: "in 2 days" next to "Tomorrow" would be confusing.
    if minutes < 48 * 60 { return "in \((minutes + 30) / 60) h" }
    return "in \(Int((Double(minutes) / 1440).rounded())) days"
}

/// "1d 13h 57m", for the Lock Screen.
func countdown(to date: Date, from now: Date, minutes: Bool = true) -> String {
    let total = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up))), days = total / 1440, hours = total % 1440 / 60
    var parts = days > 0 ? ["\(days)d"] : []
    if total >= 60 { parts.append("\(hours)h") }
    if minutes || total < 60 { parts.append("\(total % 60)m") }
    return parts.joined(separator: " ")
}

/// How long ago: "just now", "5 min ago", "2 h ago", "3 days ago".
func ago(_ date: Date, from now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return "just now" }
    if minutes < 60 { return "\(minutes) min ago" }
    if minutes < 36 * 60 { return "\(minutes / 60) h ago" }
    return "\(Int((Double(minutes) / 1440).rounded())) days ago"
}

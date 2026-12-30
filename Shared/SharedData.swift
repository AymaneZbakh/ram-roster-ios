import ActivityKit
import Foundation

/// The coming duties, as the widget needs them. No colleague's name in it.
struct WidgetRoster: Codable, Equatable {
    struct Item: Codable, Equatable {
        var title: String
        var number: String
        var from: String
        var to: String
        var report: Date
        var start: Date
        var end: Date
        var allDay: Bool?
    }

    var utc: Bool
    var items: [Item]

    init(utc: Bool, items: [Item]) { (self.utc, self.items) = (utc, items) }

    /// Every flight on its own, so the widget goes on to the flight home while the app is closed.
    init(_ coming: [Next], _ now: Date, utc: Bool) {
        let items = coming.flatMap { next -> [Item] in
            let duty = next.duty, legs = duty.flights.filter { !$0.cancelled && $0.end > now }
            if legs.isEmpty { return [Item(title: duty.title, number: "", from: "", to: "", report: duty.report, start: duty.start, end: duty.end, allDay: duty.allDay ? true : nil)] }
            return legs.map { leg in
                let before = duty.steps.last { $0.start <= leg.start && $0.key != leg.key && [.report, .flight].contains($0.kind) && !$0.cancelled }
                // Without a report of its own, the wait for a flight begins when the one before has landed.
                return Item(title: duty.title, number: leg.number, from: leg.from, to: leg.to, report: before.map { $0.kind == .report ? $0.start : $0.end } ?? duty.report, start: leg.start, end: leg.end)
            }
        }
        self.init(utc: utc, items: Array(items.prefix(16)))
    }

    func next(_ now: Date) -> Item? { items.first { $0.end > now } }

    /// When the widgets need a new picture during the next 24 hours: every hour for "in 14 h", every five minutes in the last hour before report,
    /// departure and landing, at each change of colour, and every ten minutes in flight for the plane.
    func moments(from now: Date) -> [Date] {
        let end = now.addingTimeInterval(24 * 3600)
        var dates = (0..<24).map { now.addingTimeInterval(Double($0) * 3600) }
        for item in items where item.report.addingTimeInterval(-DutyNow.soon) < end {
            for moment in Set([item.report, item.start, item.end]) { dates += (0...12).map { moment.addingTimeInterval(Double($0) * -300) } }
            if item.allDay != true { dates += [DutyNow.soon, DutyNow.near].map { item.report.addingTimeInterval(-$0) } }
            if !item.number.isEmpty { dates += stride(from: 0, to: item.end.timeIntervalSince(item.start), by: 600).map { item.start.addingTimeInterval($0) } }
        }
        return Set(dates).filter { $0 >= now && $0 < end }.sorted()
    }

    private static var file: URL? { SharedBox.url?.appending(path: "next.json") }

    static func read() -> WidgetRoster? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetRoster.self, from: data)
    }

    func save() {
        guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() { if let file { try? FileManager.default.removeItem(at: file) } }
}

/// The folder the app and its widget share. Sideloadly renames it while signing, so the name is read from the signature itself.
enum SharedBox {
    static let url: URL? = {
        let names = signed.sorted { ($0.contains("ramroster") ? 0 : 1, $0) < ($1.contains("ramroster") ? 0 : 1, $1) } + ["group.com.zbakh.ramroster"]
        return names.lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
    }()

    private static var signed: [String] {
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: file) else { return [] }
        return groups(inProfile: data)
    }

    static func groups(inProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let rights = list["Entitlements"] as? [String: Any] else { return [] }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }
}

/// The countdown on the Lock Screen and in the Dynamic Island.
struct CountdownAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var opens: Date
        var report: Date
        var departure: Date
    }

    var key: String
    /// "AT 760 to CDG"
    var title: String
    var place: String
    var utc: Bool
}

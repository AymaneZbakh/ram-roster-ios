import Foundation

struct Reminder: Equatable {
    var date: Date
    var title: String
    var body: String
}

/// Counts back from report time.
struct WakePlan: Equatable {
    var report: Date
    var ready: Int
    /// The drive to the airport.
    var travel: Int
    /// At the airport before report, to prepare the flight.
    var early: Int

    var arrive: Date { report.addingTimeInterval(Double(-early) * 60) }
    var leave: Date { arrive.addingTimeInterval(Double(-travel) * 60) }
    var wake: Date { leave.addingTimeInterval(Double(-ready) * 60) }

    /// iOS keeps 64 notifications at most per app, so only the nearest duties get theirs. Every refresh renews them.
    static func reminders(_ duties: [Duty], ready: Int, travel: Int, early: Int, now: Date, times: Times = Times(utc: false)) -> [Reminder] {
        duties.filter(\.mustReport).prefix(15).flatMap { duty -> [Reminder] in
            let plan = WakePlan(report: duty.report, ready: ready, travel: travel, early: early), report = "Report at \(times.time(duty.report)), your phone's time."
            return [Reminder(date: plan.wake, title: "Time to wake up", body: "\(duty.headline). \(report)"),
                    Reminder(date: plan.leave, title: "Time to leave", body: "\(duty.headline). \(report)")]
        }.filter { $0.date > now }
    }
}

extension Duty {
    /// Reserve can be at home, and days off have no report time.
    var mustReport: Bool { !allDay && !isFree && kind != .standby }
    /// "AT 760 to CDG" or "Simulator"
    var headline: String {
        guard let flight = flights.first(where: { !$0.cancelled }) else { return title }
        return "\(flight.number) to \(flight.to)"
    }
}

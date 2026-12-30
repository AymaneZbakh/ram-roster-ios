import ActivityKit
import Foundation

/// Starts, moves and ends the countdown to report time.
@MainActor enum Countdown {
    /// iOS shows a live activity for eight hours at most. Three before report is when it helps.
    static let lead: TimeInterval = 3 * 3600

    static func update(_ coming: [Next], on: Bool, times: Times) async {
        let now = Now.date
        let next = on && ActivityAuthorizationInfo().areActivitiesEnabled ? coming.first { $0.duty.mustReport && leaves($0) > now } : nil
        var kept = false
        for activity in Activity<CountdownAttributes>.activities {
            guard let next, !kept, activity.attributes.key == next.duty.id, activity.attributes.utc == times.isUTC else {
                await activity.end(nil, dismissalPolicy: .immediate)
                continue
            }
            kept = true
            if activity.content.state != state(next) { await activity.update(content(next)) }
        }
        guard let next, !kept else { return }
        let attributes = CountdownAttributes(key: next.duty.id, title: next.duty.headline, place: next.flight?.from ?? "", utc: times.isUTC)
        let opens = state(next).opens
        // iOS allows a start only while the app is open. In the background this fails, and the next opening does it.
        if opens <= now {
            _ = try? Activity.request(attributes: attributes, content: content(next))
        } else if #available(iOS 26.0, *), opens.timeIntervalSince(now) < 5 * 86400 {
            let alert = AlertConfiguration(title: "Report at \(times.time(next.duty.report))", body: "\(attributes.title)", sound: .default)
            _ = try? Activity.request(attributes: attributes, content: content(next), pushType: nil, style: .standard, alertConfiguration: alert, start: opens)
        }
    }

    private static func leaves(_ next: Next) -> Date { max(next.duty.report, next.duty.flights.first { !$0.cancelled }?.start ?? next.duty.report) }

    private static func state(_ next: Next) -> CountdownAttributes.ContentState {
        .init(opens: next.duty.report.addingTimeInterval(-lead), report: next.duty.report, departure: leaves(next))
    }

    private static func content(_ next: Next) -> ActivityContent<CountdownAttributes.ContentState> {
        ActivityContent(state: state(next), staleDate: next.duty.report)
    }
}

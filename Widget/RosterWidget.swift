import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RosterWidgets: WidgetBundle {
    var body: some Widget {
        NextDutyWidget()
        RingWidget()
        CountdownWidget()
    }
}

// MARK: Next duty, on the Home Screen and the Lock Screen

struct DutyEntry: TimelineEntry {
    var date: Date
    var roster: WidgetRoster?
    /// The next picture follows within a minute.
    var exact = true
}

struct DutyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DutyEntry {
        let report = Date.now.addingTimeInterval(14 * 3600)
        return DutyEntry(date: .now, roster: WidgetRoster(utc: true, items: [.init(title: "CMN → CDG", number: "AT 760", from: "CMN", to: "CDG", report: report, start: report.addingTimeInterval(3600), end: report.addingTimeInterval(14700))]))
    }

    func getSnapshot(in context: Context, completion: @escaping (DutyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : DutyEntry(date: .now, roster: .read()))
    }

    /// One picture per hour for "in 14 h", one every five minutes in the last hour before report, departure and landing, and the plane moves every ten minutes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DutyEntry>) -> Void) {
        let now = Date.now, roster = WidgetRoster.read(), end = now.addingTimeInterval(24 * 3600)
        if context.family == .accessoryRectangular {
            // The Lock Screen counts down minute by minute. New pictures are asked for before these run out; if iOS is late, it goes on without the minutes.
            let minute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60 + 60)
            let soon = (0..<180).map { DutyEntry(date: minute.addingTimeInterval(Double($0) * 60), roster: roster) }
            let later = (0..<84).map { DutyEntry(date: minute.addingTimeInterval(Double(180 + $0 * 15) * 60), roster: roster, exact: false) }
            return completion(Timeline(entries: [DutyEntry(date: now, roster: roster)] + soon + later, policy: .after(minute.addingTimeInterval(165 * 60))))
        }
        var dates = (0..<24).map { now.addingTimeInterval(Double($0) * 3600) }
        for item in roster?.items.prefix(3) ?? [] where item.report < end {
            for moment in Set([item.report, item.start, item.end]) { dates += (0...12).map { moment.addingTimeInterval(Double($0) * -300) } }
            if !item.number.isEmpty { dates += stride(from: 0, to: item.end.timeIntervalSince(item.start), by: 600).map { item.start.addingTimeInterval($0) } }
        }
        completion(Timeline(entries: Set(dates).filter { $0 >= now && $0 < end }.sorted().map { DutyEntry(date: $0, roster: roster) }, policy: .atEnd))
    }
}

struct NextDutyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: DutyProvider()) { DutyWidgetView(entry: $0) }
            .configurationDisplayName("Next duty")
            .description("Your next flight or duty, with report time.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct RingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ring", provider: DutyProvider()) { entry in
            RingFace(roster: entry.roster, date: entry.date)
                .containerBackground(for: .widget) { GlassBack() }
                .widgetURL(URL(string: "ramroster://next"))
        }
        .configurationDisplayName("Countdown ring")
        .description("A ring that closes during the last day before report.")
        .supportedFamilies([.systemSmall])
    }
}

struct DutyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DutyEntry

    var body: some View {
        DutyFace(roster: entry.roster, date: entry.date, family: family, exact: entry.exact)
            .containerBackground(for: .widget) { GlassBack() }
            .widgetURL(URL(string: "ramroster://next"))
    }
}

// MARK: Countdown to report, on the Lock Screen and in the Dynamic Island

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CountdownAttributes.self) { context in
            CountdownView(attributes: context.attributes, state: context.state, reported: context.isStale)
                .padding(18) // No colour behind it: iOS then puts its own glass there.
        } dynamicIsland: { context in
            let state = context.state, times = Times(utc: context.attributes.utc)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    CountdownView(attributes: context.attributes, state: state, reported: context.isStale).padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "airplane").foregroundStyle(Color.islandRed)
            } compactTrailing: {
                if context.isStale { Text(times.time(state.departure)).fontWeight(.semibold) } else { TimeLeft(to: state.report, from: state.opens).frame(width: 62) }
            } minimal: {
                Image(systemName: "airplane").foregroundStyle(Color.islandRed)
            }
        }
    }
}

private struct CountdownView: View {
    let attributes: CountdownAttributes
    let state: CountdownAttributes.ContentState
    /// iOS redraws the activity at report time without waking the app.
    let reported: Bool

    var body: some View {
        let times = Times(utc: attributes.utc)
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(reported ? "Departure at" : "Report in")
                Spacer()
                if reported { Text(times.time(state.departure)).font(.system(size: 34, weight: .bold)) } else {
                    TimeLeft(to: state.report, from: state.opens).font(.system(size: 34, weight: .bold))
                }
            }
            if !reported, state.opens < state.report {
                ProgressView(timerInterval: state.opens...state.report, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }).tint(Color.islandRed)
            }
            HStack {
                Text(attributes.title)
                Spacer()
                Text("Report \(times.time(state.report))\(attributes.place.isEmpty ? "" : " at \(attributes.place)")")
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Counts down by itself, second after second.
private struct TimeLeft: View {
    let to: Date
    let from: Date

    var body: some View {
        Text(timerInterval: min(from, to)...to, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
    }
}

private extension Color {
    static let islandRed = Color(red: 1, green: 0.28, blue: 0.36)
}

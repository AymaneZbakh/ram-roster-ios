import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RosterWidgets: WidgetBundle {
    var body: some Widget {
        NextDutyWidget()
        CountdownWidget()
    }
}

// MARK: Next duty, on the Home Screen and the Lock Screen

struct DutyEntry: TimelineEntry {
    var date: Date
    var roster: WidgetRoster?
    var item: WidgetRoster.Item? { roster?.next(date) }
    var times: Times { Times(utc: roster?.utc ?? true) }
}

struct DutyProvider: TimelineProvider {
    func placeholder(in context: Context) -> DutyEntry {
        let report = Date.now.addingTimeInterval(14 * 3600)
        return DutyEntry(date: .now, roster: WidgetRoster(utc: true, items: [.init(title: "CMN → CDG", number: "AT 760", from: "CMN", to: "CDG", report: report, start: report.addingTimeInterval(3600), end: report.addingTimeInterval(14700))]))
    }

    func getSnapshot(in context: Context, completion: @escaping (DutyEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : DutyEntry(date: .now, roster: .read()))
    }

    /// One picture per hour for "in 14 h", one per quarter in the last hour, and one when a duty ends.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DutyEntry>) -> Void) {
        let now = Date.now, roster = WidgetRoster.read(), end = now.addingTimeInterval(24 * 3600)
        var dates = (0..<24).map { now.addingTimeInterval(Double($0) * 3600) }
        for item in roster?.items.prefix(3) ?? [] {
            dates += [item.end, item.report, item.report.addingTimeInterval(-900), item.report.addingTimeInterval(-1800), item.report.addingTimeInterval(-2700), item.report.addingTimeInterval(-3600)]
        }
        completion(Timeline(entries: dates.filter { $0 >= now && $0 < end }.sorted().map { DutyEntry(date: $0, roster: roster) }, policy: .atEnd))
    }
}

struct NextDutyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: DutyProvider()) { DutyWidgetView(entry: $0) }
            .configurationDisplayName("Next duty")
            .description("Your next flight or duty, with report time.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct DutyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DutyEntry

    var body: some View {
        Group {
            if let item = entry.item { filled(item) } else {
                Text(entry.roster == nil ? "Open RAM Roster" : "No duty planned").font(family == .accessoryInline ? .body : .headline).foregroundStyle(.secondary)
            }
        }
        .containerBackground(Color.card, for: .widget)
        .widgetURL(URL(string: "ramroster://next"))
    }

    private func day(_ item: WidgetRoster.Item) -> String {
        let today = entry.times.day(entry.date), day = entry.times.day(item.start), days = today.days(to: day)
        return days <= 0 ? "Today" : days == 1 ? "Tomorrow" : days < 7 ? Times.short(day) : Times.dated(day)
    }

    private func wait(_ item: WidgetRoster.Item) -> String {
        item.report > entry.date ? until(item.report, from: entry.date, exact: false) : item.start > entry.date ? "leaves \(until(item.start, from: entry.date, exact: false))" : "now"
    }

    private func route(_ item: WidgetRoster.Item) -> String { item.number.isEmpty ? item.title : "\(item.from) → \(item.to)" }

    @ViewBuilder private func filled(_ item: WidgetRoster.Item) -> some View {
        let times = entry.times
        switch family {
        case .accessoryInline:
            Text("\(route(item)), \(day(item)) \(times.time(item.report))")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(route(item)).font(.headline).widgetAccentable()
                Text("\(day(item))\(item.number.isEmpty ? "" : ", \(item.number)")")
                Text("Report \(times.time(item.report)), \(wait(item))")
            }
            .font(.caption).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 2) {
                Text(wait(item)).font(.footnote.weight(.semibold)).foregroundStyle(Color.brandText)
                Text(item.number.isEmpty ? item.title : item.to).font(.system(size: 36, weight: .bold)).tracking(-1).minimumScaleFactor(0.5)
                Text("\(day(item))\(item.number.isEmpty ? "" : ", \(item.number)")").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                fact("Report", times.time(item.report))
                fact(item.number.isEmpty ? "Until" : "Dep.", times.time(item.number.isEmpty ? item.end : item.start))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(day(item))\(item.number.isEmpty ? "" : ", \(item.number)")").foregroundStyle(.secondary)
                    Spacer()
                    Text(wait(item)).fontWeight(.semibold).foregroundStyle(Color.brandText)
                }
                .font(.subheadline)
                Text(route(item)).font(.system(size: 38, weight: .bold)).tracking(-1).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                HStack {
                    fact("Report", times.time(item.report))
                    Spacer()
                    fact(item.number.isEmpty ? "From" : "Dep.", times.time(item.start))
                    Spacer()
                    fact(item.number.isEmpty ? "To" : "Arr.", times.time(item.end))
                }
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        Text("\(name) \(Text(value).fontWeight(.semibold))").font(.subheadline)
    }
}

// MARK: Countdown to report, on the Lock Screen and in the Dynamic Island

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CountdownAttributes.self) { context in
            CountdownView(attributes: context.attributes, state: context.state, reported: context.isStale)
                .padding(18)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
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
            .font(.subheadline).foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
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

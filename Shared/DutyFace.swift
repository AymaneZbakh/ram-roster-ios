import SwiftUI
import WidgetKit

/// What the next-duty widget shows, for each of its shapes. The tests draw it too.
struct DutyFace: View {
    let roster: WidgetRoster?
    let date: Date
    let family: WidgetFamily

    /// With a clear or tinted Home Screen, iOS draws everything in white on its own glass.
    @Environment(\.widgetRenderingMode) private var mode
    private var times: Times { Times(utc: roster?.utc ?? true) }
    private var red: Color { mode == .fullColor ? .brandText : .primary }

    var body: some View {
        if let item = roster?.next(date) { filled(item) } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "airplane").font(.title3)
                    Text(roster == nil ? "Open" : "Free").font(.caption2)
                }
            }
        } else {
            Text(roster == nil ? "Open Roster" : "No duty planned").font(family == .accessoryInline ? .body : .headline).foregroundStyle(.secondary)
        }
    }

    private func days(_ item: WidgetRoster.Item) -> Int { times.day(date).days(to: times.day(item.start)) }

    private func day(_ item: WidgetRoster.Item) -> String {
        let days = days(item), day = times.day(item.start)
        return days <= 0 ? "Today" : days == 1 ? "Tomorrow" : days < 7 ? Times.short(day) : Times.dated(day)
    }

    private func wait(_ item: WidgetRoster.Item) -> String {
        item.report > date ? until(item.report, from: date, exact: false) : item.start > date ? "leaves \(until(item.start, from: date, exact: false))" : "now"
    }

    private func route(_ item: WidgetRoster.Item) -> String { item.number.isEmpty ? item.title : "\(item.from) → \(item.to)" }

    @ViewBuilder private func filled(_ item: WidgetRoster.Item) -> some View {
        switch family {
        case .accessoryInline:
            Text("\(route(item)), \(day(item)) \(times.time(item.report))")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -1) {
                    Text(item.number.isEmpty ? item.title : item.to).font(.system(size: 13, weight: .bold)).widgetAccentable()
                    Text(times.time(item.report)).font(.system(size: 18, weight: .bold))
                    Text(days(item) <= 0 ? "Today" : Times.short(times.day(item.start))).font(.system(size: 11, weight: .medium))
                }
                .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 7)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(route(item)).font(.headline).widgetAccentable()
                Text("\(day(item))\(item.number.isEmpty ? "" : ", \(item.number)")")
                Text("Report \(times.time(item.report)), \(wait(item))")
            }
            .font(.caption).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 2) {
                Text(wait(item)).font(.footnote.weight(.semibold)).foregroundStyle(red).widgetAccentable()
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
                    Text(wait(item)).fontWeight(.semibold).foregroundStyle(red).widgetAccentable()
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

/// Glass for the normal Home Screen, where iOS gives widgets none: light from the top, a bright edge, a hint of the app's red.
/// iOS takes it away and puts its own Liquid Glass there when the Home Screen is clear or tinted.
struct GlassBack: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            LinearGradient(colors: dark ? [Color(white: 0.24), Color(white: 0.11)] : [.white, Color(red: 0.89, green: 0.91, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color.brand.opacity(dark ? 0.34 : 0.16), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 190)
            RadialGradient(colors: [.white.opacity(dark ? 0.14 : 0.9), .clear], center: .topLeading, startRadius: 0, endRadius: 150)
            ContainerRelativeShape().strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.5 : 1), .white.opacity(0.06), .white.opacity(dark ? 0.24 : 0.8)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        }
    }
}

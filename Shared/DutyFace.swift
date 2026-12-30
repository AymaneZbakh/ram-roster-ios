import SwiftUI
import WidgetKit

/// One duty at one moment, in the words the widgets use.
struct DutyNow {
    let item: WidgetRoster.Item
    let date: Date
    let times: Times

    var isFlight: Bool { !item.number.isEmpty }
    var allDay: Bool { item.allDay == true }

    /// The time to be ready for: report, then departure, then landing.
    var coming: (name: String, at: Date) {
        if date < item.report { return (isFlight || item.report < item.start ? "Report" : "Starts", item.report) }
        if date < item.start { return (isFlight ? "Departure" : "Starts", item.start) }
        return (isFlight ? "Arrival" : "Ends", item.end)
    }

    /// How close it is. This gives the widgets their colour.
    enum Stage { case calm, soon, near, running }
    var stage: Stage {
        if date >= item.start { return .running }
        let left = item.report.timeIntervalSince(date)
        return allDay || left > Self.soon ? .calm : left > Self.near ? .soon : .near
    }
    static let soon: TimeInterval = 6 * 3600, near: TimeInterval = 2 * 3600

    var name: String { allDay ? day : coming.name }
    /// Where the whole word does not fit.
    var shortName: String { ["Departure": "Dep.", "Arrival": "Arr."][name] ?? name }
    var time: String { allDay ? "All day" : times.time(coming.at) }
    var wait: String { allDay && days <= 0 ? "today" : until(coming.at, from: date, exact: false) }

    /// The same without "in", for the middle of the ring.
    var left: String { wait.hasPrefix("in ") ? String(wait.dropFirst(3)) : wait }

    /// How full the ring is, from 0 to 1: it closes over the 24 hours before take-off, then once more with the flight.
    var done: Double {
        let begun = date >= item.start, from = begun ? item.start : item.start.addingTimeInterval(-24 * 3600), whole = (begun ? item.end : item.start).timeIntervalSince(from)
        return whole <= 0 ? 1 : min(1, max(0, date.timeIntervalSince(from) / whole))
    }

    /// Where the plane is on its way: in the middle until the flight has begun.
    var place: Double { isFlight && date > item.start && date < item.end ? date.timeIntervalSince(item.start) / item.end.timeIntervalSince(item.start) : 0.5 }

    private var first: Day { allDay ? Day(item.start, .gmt) : times.day(item.start) }
    var days: Int { times.day(date).days(to: first) }
    var day: String { days <= 0 ? "Today" : days == 1 ? "Tomorrow" : days < 7 ? Times.short(first) : Times.dated(first) }
    var shortDay: String { days <= 0 ? "Today" : Times.short(first) }
    var route: String { isFlight ? "\(item.from) → \(item.to)" : item.title }

    /// The Lock Screen has room for one time: take-off, then landing.
    var lockTime: Date { date < item.start ? item.start : item.end }
    var lockClock: String { allDay ? "All day" : times.time(lockTime) }
    /// "TODAY", "TMRW" or "FRI", then "LANDS" once the flight has begun.
    var tag: String {
        if !allDay, date >= item.start { return isFlight ? "LANDS" : "ENDS" }
        return days <= 0 ? "TODAY" : days == 1 ? "TMRW" : Times.short(first).prefix(3).uppercased()
    }
    /// "31 Dec, 16:00 UTC"
    var lockDate: String {
        if allDay { return Times.brief(first) }
        let clock = isFlight || date >= item.start ? lockClock : times.span(item.start, item.end)
        return "\(Times.brief(times.day(lockTime))), \(clock)\(times.isUTC ? " UTC" : "")"
    }

    /// The small line under the route.
    var detail: String {
        if allDay { return "" }
        if date >= item.start { return isFlight ? item.number : day }
        let name = isFlight ? "departure" : "until", time = times.time(isFlight ? item.start : item.end)
        // Departure is the big time already once the crew has reported.
        if isFlight, date >= item.report { return "\(item.number), lands \(times.time(item.end))" }
        return days <= 0 ? "\(name.capitalized) \(time)" : "\(day), \(isFlight ? "dep." : name) \(time)"
    }
}

/// What the next-duty widget shows, for each of its shapes. The tests draw it too.
struct DutyFace: View {
    let roster: WidgetRoster?
    let date: Date
    let family: WidgetFamily
    /// Whether this picture is replaced within a minute. If not, the countdown leaves the minutes out.
    var exact = true

    var body: some View {
        if let item = roster?.next(date) { filled(DutyNow(item: item, date: date, times: Times(utc: roster?.utc ?? true))) } else if family == .accessoryCircular {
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

    @ViewBuilder private func filled(_ duty: DutyNow) -> some View {
        switch family {
        case .accessoryInline:
            Text("\(duty.route), \(duty.shortDay) \(duty.lockClock)")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -1) {
                    Text(duty.isFlight ? duty.item.to : duty.item.title).font(.system(size: 13, weight: .bold)).widgetAccentable()
                    Text(duty.lockClock).font(.system(size: 18, weight: .bold))
                    Text(duty.shortDay).font(.system(size: 11, weight: .medium))
                }
                .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 7)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(duty.route).font(.system(size: 14, weight: .bold)).widgetAccentable()
                Text("\(duty.tag)  \(duty.allDay ? "all day" : countdown(to: duty.lockTime, from: date, minutes: exact))").font(.system(size: 13, weight: .semibold))
                Group {
                    if duty.isFlight { Text(duty.item.number.replacing(" ", with: "")) }
                    Text(duty.lockDate)
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall: small(duty)
        default: wide(duty)
        }
    }

    /// The time to be there, very big, and for that a little thinner than the other letters.
    private func small(_ duty: DutyNow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    Text(duty.name)
                    Text(duty.shortName)
                }
                .font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                WaitPill(text: duty.wait, size: 12, color: duty.stage.label)
            }
            Spacer(minLength: 0)
            Text(duty.time).font(.custom("Montserrat-Bold", fixedSize: 44)).tracking(-1.5).minimumScaleFactor(0.4)
            Spacer(minLength: 0)
            if duty.isFlight {
                HStack(spacing: 5) {
                    Text(duty.item.from).fixedSize()
                    RouteMark()
                    Text(duty.item.to).fixedSize()
                }
                .font(.block(15))
            } else {
                Text(duty.item.title).font(.block(17)).minimumScaleFactor(0.5)
            }
            Text(duty.detail).font(.system(size: 12)).foregroundStyle(.secondary).minimumScaleFactor(0.7).padding(.top, 3)
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Like the red card of the app: both cities with the plane between them.
    private func wide(_ duty: DutyNow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if duty.isFlight {
                HStack(spacing: 10) {
                    Text(duty.item.from).fixedSize()
                    RouteMark(place: duty.place, curved: true).frame(height: 32)
                    Text(duty.item.to).fixedSize()
                }
                .font(.block(33)).tracking(-1)
                HStack {
                    Text(duty.times.time(duty.item.start)).fontWeight(.semibold)
                    Spacer()
                    Text("\(duty.day), \(duty.item.number)").foregroundStyle(.secondary)
                    Spacer()
                    Text(duty.times.time(duty.item.end)).fontWeight(.semibold)
                }
                .font(.system(size: 14)).minimumScaleFactor(0.8)
            } else {
                Text(duty.item.title).font(.block(33)).tracking(-1).minimumScaleFactor(0.5)
                Text(duty.allDay ? "All day" : "\(duty.day), \(duty.times.span(duty.item.start, duty.item.end))").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    if !duty.allDay { Text(duty.name).font(.system(size: 13)).foregroundStyle(.secondary) }
                    Text(duty.allDay ? duty.day : duty.time).font(.block(25)).tracking(-0.5)
                }
                Spacer()
                WaitPill(text: duty.wait, size: 14, color: duty.stage.label)
            }
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The countdown ring: it closes during the last day before take-off, from green to orange to red, then in blue with the flight.
/// It has its own margins, smaller than those of iOS, so that the words stay clear of the ring.
struct RingFace: View {
    let roster: WidgetRoster?
    let date: Date

    var body: some View {
        let duty = roster?.next(date).map { DutyNow(item: $0, date: date, times: Times(utc: roster?.utc ?? true)) }
        VStack(spacing: 6) {
            Ring(done: duty?.done ?? 0, color: duty?.stage.color ?? .quiet) {
                if let duty {
                    Text(duty.isFlight ? duty.item.to : duty.item.title).font(.block(23)).tracking(-0.5).minimumScaleFactor(0.4)
                    Text(duty.left).font(.system(size: 13, weight: .semibold)).minimumScaleFactor(0.6).modifier(Accent(color: duty.stage.color))
                }
            }
            if let duty {
                Text("\(duty.name) \(Text(duty.time).fontWeight(.semibold))").font(.system(size: 14)).minimumScaleFactor(0.7)
            } else {
                Text(roster == nil ? "Open Roster" : "No duty planned").font(.system(size: 14)).foregroundStyle(.secondary).minimumScaleFactor(0.7)
            }
        }
        .lineLimit(1).frame(maxWidth: .infinity).padding(.vertical, 11).padding(.horizontal, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct Ring<Middle: View>: View {
    let done: Double
    let color: Color
    @ViewBuilder let middle: Middle

    var body: some View {
        GeometryReader { geo in
            let plane: CGFloat = 18, line: CGFloat = 6.5, size = min(geo.size.width, geo.size.height) - plane, around = Double.pi * Double(size)
            // The line leaves room for the plane, before and after it.
            let gap = min(0.2, Double(plane * 0.55 + line) / max(1, around))
            ZStack {
                Circle().trim(from: min(1, done + gap), to: min(1, 1 - max(0, gap - done))).stroke(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                Circle().trim(from: max(0, done + gap - 1), to: max(0, done - gap)).stroke(style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)).modifier(Accent(color: color))
                Image(systemName: "airplane").font(.system(size: plane, weight: .semibold)).offset(y: -size / 2).rotationEffect(.degrees(360 * done)).modifier(Accent(color: color)).accessibilityHidden(true)
                VStack(spacing: 0) { middle }.padding(.horizontal, size * 0.12)
            }
            .frame(width: size, height: size).position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

/// The way from one city to the other, standing still, as widgets do.
struct RouteMark: View {
    var place = 0.5
    var curved = false

    var body: some View {
        GeometryReader { geo in
            let dot: CGFloat = 6, plane: CGFloat = curved ? 20 : 14, width: CGFloat = 2.2
            let curve = RouteCurve(size: geo.size, dot: curved ? dot : width, plane: curved ? plane : geo.size.height, flat: !curved)
            let room = Double(plane / max(1, geo.size.width))
            ZStack {
                curve.path.trim(from: 0, to: max(0, place - room * (curved ? 0.65 : 0.8))).stroke(style: StrokeStyle(lineWidth: width, lineCap: .round))
                curve.path.trim(from: min(1, place + room * (curved ? 0.75 : 0.95)), to: 1).stroke(style: StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.1, curved ? 6.5 : 5]))
                if curved {
                    Circle().frame(width: dot, height: dot).position(curve.point(0))
                    Circle().frame(width: dot, height: dot).position(curve.point(1))
                }
                Image(systemName: "airplane").font(.system(size: plane)).rotationEffect(curve.angle(place)).position(curve.point(place))
            }
        }
        .frame(height: curved ? nil : 16)
        .modifier(Accent())
        .accessibilityHidden(true)
    }
}

/// "in 14 h", white on the colour of the moment. With a clear or tinted Home Screen, on a lighter piece of the same glass.
private struct WaitPill: View {
    let text: String
    let size: CGFloat
    let color: Color
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Text(text).font(.system(size: size, weight: .semibold)).foregroundStyle(.white).fixedSize()
            .padding(.horizontal, size * 0.72).padding(.vertical, size * 0.3)
            .background(mode == .fullColor ? color : Color.primary.opacity(0.25), in: Capsule())
    }
}

private extension DutyNow.Stage {
    /// For lines and letters.
    var color: Color { switch self { case .calm: .calm; case .soon: .soon; case .near: .brandText; case .running: .sea } }
    /// Behind white letters, the same by day and by night.
    var label: Color { switch self { case .calm: .calmLabel; case .soon: .soonLabel; case .near: .brand; case .running: .seaLabel } }
}

/// The app's red, or another colour. With a clear or tinted Home Screen, iOS draws everything in white or in the chosen colour on its own glass.
private struct Accent: ViewModifier {
    var color = Color.brandText
    @Environment(\.widgetRenderingMode) private var mode
    func body(content: Content) -> some View { content.foregroundStyle(mode == .fullColor ? color : .primary).widgetAccentable() }
}

private extension Font {
    /// The letters of the red card. A widget cannot grow, so they keep their size.
    static func block(_ size: CGFloat) -> Font { .custom("Montserrat-ExtraBold", fixedSize: size) }
}

/// White in light mode, black glass in dark mode: a soft shine from above and a bright edge.
/// iOS takes it away and puts its own Liquid Glass there when the Home Screen is clear or tinted.
struct GlassBack: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            dark ? Color.black : .white
            if dark { LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.32)) }
            ContainerRelativeShape().strokeBorder(LinearGradient(colors: dark ? [.white.opacity(0.62), .white.opacity(0.08), .white.opacity(0.32)] : [.black.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        }
    }
}

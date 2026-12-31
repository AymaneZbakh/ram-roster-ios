import SwiftUI

struct RosterPage: View {
    @Environment(RosterStore.self) private var store
    @Binding var month: Month
    let times: Times
    var side: Side?
    let open: (Sheet) -> Void
    @State private var showPast = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = Now.date, today = times.day(now)
            Columns(side: side, times: times) { ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ProblemCard(times: times, open: open)
                    WatchCard { open(.watch) }
                    if let roster = store.roster {
                        if month == Month(today) {
                            if let next = roster.next(now) {
                                Button { open(.duty(next.duty.id)) } label: { BoardingPass(next: next, now: now, times: times) }.buttonStyle(Pressed()).accessibilityIdentifier("boarding pass")
                            }
                            NewsCard(now: now, times: times) { open(.changes) }
                        }
                        total(roster)
                        plan(roster, today)
                        more
                    } else {
                        ProgressView("Getting your roster").frame(maxWidth: .infinity).padding(.top, 160)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
                .frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            // Next to an open duty the shadow of the red card may go past the edge of the list, or else it stops in a straight line.
            .scrollClipDisabled(side != nil)
            .refreshable { await store.refresh() } }
            .background { PageBack(side: side) }
            .pinnedBar(sky: side != nil) { TopBar(month: $month, times: times) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: showPast)
        .onChange(of: month) { showPast = false }
    }

    @ViewBuilder private func plan(_ roster: Roster, _ today: Day) -> some View {
        let rows = roster.rows(month, times, today: today), left = rows.filter { $0.days.last! >= today }
        let folds = month == Month(today) && left.count < rows.count && !left.isEmpty
        Heading(title: "Planning", note: times.isUTC ? "UTC times" : "Phone's time") {
            if folds {
                Button(showPast ? "Hide earlier" : "Earlier days") { withAnimation(.snappy) { showPast.toggle() } }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.brandText).buttonStyle(.plain)
            }
        }
        Card {
            let shown = folds && !showPast ? left : rows
            if shown.isEmpty { Text("Nothing in the roster").foregroundStyle(.secondary).row() }
            ForEach(shown) { row in
                RowView(row: row, isToday: row.days == [today], marks: store.marks, chosen: side?.duty) { open(.duty($0)) }
                if row.id != shown.last?.id { Line() }
            }
        }
    }

    @ViewBuilder private func total(_ roster: Roster) -> some View {
        let totals = roster.totals(month, times)
        Heading(title: month == Month(times.day(Now.date)) ? "This month" : Times.title(month))
        HStack(spacing: 10) {
            tile("Block hours", hm(totals.block))
            tile("Flights", "\(totals.flights)")
            tile("Days free", "\(totals.free)")
        }
    }

    /// Below the roster, so the next days stay in sight when the app opens.
    @ViewBuilder private var more: some View {
        Card {
            link("Hours and limits", "gauge.with.dots.needle.50percent") { open(.hours) }
            Line()
            link("Flying with", "person.2") { open(.colleagues) }
        }
        .padding(.top, 16)
        if let checked = store.checked {
            Text("Updated \(ago(checked, from: Now.date))").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 16)
        }
    }

    private func tile(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func link(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(Color.brandText).frame(width: 28).accessibilityHidden(true)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .row()
        }
        .buttonStyle(.plain)
    }
}

extension Font {
    /// The letters of the red card: Montserrat, half bold, and lighter for the small words. Only the two cities are very bold. The other pages use Apple's font.
    static func card(_ size: CGFloat, _ style: Font.TextStyle, bold: Bool = true) -> Font { .custom(bold ? "Montserrat-SemiBold" : "Montserrat-Medium", size: size, relativeTo: style) }
}

private extension Color {
    /// The shadows on and under the red card: a very dark red, softer to the eye than black.
    static let depth = Color(red: 0.25, green: 0, blue: 0.06)
}

/// The next duty as a red boarding pass.
struct BoardingPass: View {
    let next: Next
    let now: Date
    let times: Times
    @Environment(\.colorScheme) private var scheme

    private var duty: Duty { next.duty }

    private var day: String {
        let today = times.day(now), day = duty.allDay ? Day(duty.start, .gmt) : times.day(next.flight?.start ?? duty.start)
        switch today.days(to: day) {
        case ...0: return "Today"
        case 1: return "Tomorrow"
        case 2...6: return Times.long(day)
        default: return Times.dated(day)
        }
    }

    /// Time left until report, then until departure.
    private var wait: String {
        if duty.report > now { return until(duty.report, from: now) }
        guard let flight = next.flight else { return "now" }
        return flight.start > now ? "departs \(until(flight.start, from: now))" : "lands \(until(flight.end, from: now))"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(next.flight.map { "\(day), \($0.number)" } ?? day).font(.card(13.5, .subheadline)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Text(wait).contentTransition(.numericText()).animation(.snappy, value: wait).font(.card(12.5, .subheadline)).lineLimit(1).fixedSize().foregroundStyle(Color.brand).padding(.horizontal, 11).padding(.vertical, 5).background { Capsule().fill(.white).shadow(color: .depth.opacity(0.35), radius: 5, y: 3) }
                }
                if let flight = next.flight { route(flight) } else {
                    Text(duty.title).font(.custom("Montserrat-ExtraBold", size: 34, relativeTo: .largeTitle)).shadow(color: .depth.opacity(0.45), radius: 5, y: 3).lineLimit(2).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
            tear
            HStack(alignment: .top) {
                let facts = self.facts
                ForEach(facts.indices, id: \.self) { n in
                    if n > 0 { Spacer(minLength: 6) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(facts[n].0).font(.card(11.5, .footnote, bold: false)).foregroundStyle(Color.rose)
                        Text(facts[n].1).font(.card(14, .headline))
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background { RedLight() }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        // The shadow belongs to a still shape under the card, so the moving light does not draw it again and again.
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.brand)
                .shadow(color: scheme == .dark ? .brand.opacity(0.4) : .depth.opacity(0.16), radius: 3, y: 2)
                .shadow(color: scheme == .dark ? .brand.opacity(0.35) : .depth.opacity(0.38), radius: 16, y: 11)
        }
        .accessibilityElement(children: .combine)
    }

    private func route(_ flight: Step) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(flight.from).fixedSize().shadow(color: .depth.opacity(0.45), radius: 5, y: 3)
                RouteArc(progress: flight.progress(now), small: true).frame(height: 38).padding(.bottom, 4)
                Text(flight.to).fixedSize().shadow(color: .depth.opacity(0.45), radius: 5, y: 3)
            }
            .font(.custom("Montserrat-ExtraBold", fixedSize: 42)).tracking(-1.5)
            HStack(alignment: .firstTextBaseline) {
                Text("\(Text(times.time(flight.start)).font(.card(17, .title3)).foregroundStyle(.white)) \(Airports.city(flight.from))")
                Spacer()
                Text("\(Airports.city(flight.to)) \(Text(times.time(flight.end)).font(.card(17, .title3)).foregroundStyle(.white))")
            }
            .font(.card(13, .subheadline, bold: false)).foregroundStyle(Color.rose).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var facts: [(String, String)] {
        if duty.allDay { return [("Starts", Times.short(Day(duty.start, .gmt)))] }
        guard let flight = next.flight else { return [("From", times.time(duty.start)), ("To", times.time(duty.end)), ("Length", hm(Int(duty.end.timeIntervalSince(duty.start) / 60)))] }
        let home = duty.flights.last { !$0.cancelled }?.end ?? duty.end, last = times.day(home)
        return [("Report", times.time(duty.report)), ("Block", hm(flight.block)), ("Aircraft", flight.tail.isEmpty ? "–" : flight.tail),
                ("Back", last == times.day(flight.start) ? times.time(home) : Times.short(last))]
    }

    /// The line where the stub would be torn off.
    private var tear: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 1))
            p.addLine(to: CGPoint(x: 2000, y: 1))
        }
        .stroke(Color.rose, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        .frame(height: 2).clipped().padding(.horizontal, 14)
        .accessibilityHidden(true)
    }
}

/// Appears only when something changed that has not been looked at.
struct NewsCard: View {
    @Environment(RosterStore.self) private var store
    let now: Date
    let times: Times
    let open: () -> Void

    var body: some View {
        let news = store.news, month = news.first { $0.kind == .month }
        if let latest = month ?? news.first {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: month == nil ? "arrow.left.arrow.right" : "calendar").font(.subheadline.weight(.semibold)).foregroundStyle(Color.amberText).frame(width: 38, height: 38).background(Color.amberCard, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(news.count == 1 || month != nil ? headline(latest) : "\(news.count) roster changes").font(.headline)
                        Text(when(latest, alone: news.count == 1)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("news")
            .padding(.top, 12)
        }
    }

    private func when(_ change: Change, alone: Bool) -> String {
        if change.kind == .month { return change.line(times) }
        return alone ? "\(Times.long(times.day(change.date))), changed \(ago(change.seen, from: now))" : "The latest \(ago(change.seen, from: now))"
    }

    private func headline(_ change: Change) -> String {
        guard change.kind == .moved, let new = change.values(times)?.new else { return change.title }
        return "\(change.name) moved to \(new)"
    }
}

/// One line of the month.
struct RowView: View {
    let row: Row
    var isToday = false
    var marks: [String: String] = [:]
    /// The duty open on the right of an iPad.
    var chosen: String?
    let open: (String) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var side = 60

    /// The lines of one duty together. An iPad marks them as one: a mark for each line would lie over the next one.
    private var groups: [[Entry]] {
        row.entries.reduce(into: []) { groups, entry in
            if let duty = entry.duty, groups.last?.last?.duty == duty { groups[groups.count - 1].append(entry) } else { groups.append([entry]) }
        }
    }

    private var label: String {
        if isToday { return "Today" }
        guard let first = row.days.first, let last = row.days.last, first != last else { return Times.short(row.days[0]) }
        return "\(first.day) – \(last.day)"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.subheadline.weight(isToday ? .semibold : .regular)).foregroundStyle(isToday ? Color.brandText : .secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: side, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(groups, id: \.self) { lines in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(lines, id: \.self) { entry in
                            if let duty = entry.duty {
                                Button { open(duty) } label: { EntryView(entry: entry, mark: marks[entry.key]) }.buttonStyle(.plain)
                                    .accessibilityAddTraits(duty == chosen ? .isSelected : [])
                            } else {
                                EntryView(entry: entry)
                            }
                        }
                    }
                    .background { if let duty = lines[0].duty, duty == chosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.brand.opacity(0.1)).padding(.horizontal, -8).padding(.vertical, -6) } }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

struct EntryView: View {
    let entry: Entry
    var mark: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Dot(color: entry.color.dot, hollow: entry.color == .layover).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 1) {
                // In a narrow list the flight number goes under the route, so that "CMN → CDG" stays in one piece.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name.lineLimit(1)
                        note
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        name.lineLimit(2)
                        note
                    }
                }
                if !entry.time.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(entry.time).font(.subheadline).foregroundStyle(.secondary).strikethrough(entry.cancelled)
                        if entry.cancelled { Badge(text: "Cancelled") } else if let mark { Badge(text: mark) }
                    }
                }
            }
            Spacer(minLength: 0)
            if !entry.length.isEmpty { Text(entry.length).fontWeight(.semibold).monospacedDigit() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var name: Text { title.fontWeight(.medium).strikethrough(entry.cancelled) }

    @ViewBuilder private var note: some View {
        if !entry.note.isEmpty { Text(entry.note).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
    }

    private var title: Text {
        guard entry.route.count == 2 else { return Text(entry.title) }
        return Text("\(entry.route[0]) \(Text("→").foregroundStyle(.secondary)) \(entry.route[1])")
    }
}

extension Entry.Color {
    var dot: SwiftUI.Color {
        switch self {
        case .flight: .brand
        case .layover: .sea
        case .standby: .amber
        case .training: .violet
        case .medical, .other: .aircraftGrey
        case .free: .quiet
        }
    }

    /// Ribbon in the calendar: its background and its words.
    var label: (back: SwiftUI.Color, words: SwiftUI.Color) {
        switch self {
        case .flight: (.flightCard, .flightText)
        case .layover: (.seaCard, .seaText)
        case .standby: (.amberCard, .amberText)
        case .training: (.violetCard, .violetText)
        case .medical, .other, .free: (.tile, .primary)
        }
    }

    /// The ribbon of the duty you touched, in its full colour.
    var full: (back: SwiftUI.Color, words: SwiftUI.Color) { self == .flight ? (.brand, .white) : (label.words, label.back) }
}

extension Color {
    static let aircraftGrey = Color(uiColor: .systemGray)
}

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
                                Button { open(.duty(next.duty.id)) } label: { BoardingPass(next: next, now: now, times: times, me: roster.crewId) }.buttonStyle(Pressed()).accessibilityIdentifier("boarding pass")
                            }
                            NewsCard(now: now, times: times) { open(.changes) }
                        }
                        plan(roster, today)
                        total(roster)
                    } else {
                        ProgressView("Getting your roster").frame(maxWidth: .infinity).padding(.top, 160)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
                .frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            .refreshable { await store.refresh() } }
            .background(Color.base)
            .pinnedBar { TopBar(month: $month, times: times) }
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
        Card {
            link("Hours and limits", "gauge.with.dots.needle.50percent") { open(.hours) }
            Line()
            link("Flying with", "person.2") { open(.colleagues) }
        }
        .padding(.top, 12)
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

/// The next duty as a red boarding pass.
struct BoardingPass: View {
    let next: Next
    let now: Date
    let times: Times
    /// Your crew number.
    let me: String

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
        return flight.start > now ? "leaves \(until(flight.start, from: now))" : "lands \(until(flight.end, from: now))"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(next.flight.map { "\(day), \($0.number)" } ?? day).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(wait).contentTransition(.numericText()).animation(.snappy, value: wait).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand).padding(.horizontal, 12).padding(.vertical, 5).background(.white, in: Capsule())
                }
                if let flight = next.flight { route(flight) } else {
                    Text(duty.title).font(.system(size: 38, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
            tear
            HStack(alignment: .top) {
                let facts = self.facts
                ForEach(facts.indices, id: \.self) { n in
                    if n > 0 { Spacer(minLength: 6) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(facts[n].0).font(.footnote).foregroundStyle(Color.rose)
                        Text(facts[n].1).font(.headline)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12)
            let details = Self.details(next, me: me)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                ForEach(Array(stride(from: 0, to: details.count, by: 2)), id: \.self) { n in
                    GridRow {
                        detail(details[n])
                        if n + 1 < details.count { detail(details[n + 1]) }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, details.isEmpty ? 0 : 12).padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background { RedLight() }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func route(_ flight: Step) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(flight.from).fixedSize()
                RouteArc(progress: flight.progress(now), small: true).frame(height: 38).padding(.bottom, 4)
                Text(flight.to).fixedSize()
            }
            .font(.system(size: 46, weight: .bold)).tracking(-1.5)
            HStack(alignment: .firstTextBaseline) {
                Text("\(Text(times.time(flight.start)).font(.title3.weight(.bold)).foregroundStyle(.white)) \(Airports.city(flight.from))")
                Spacer()
                Text("\(Airports.city(flight.to)) \(Text(times.time(flight.end)).font(.title3.weight(.bold)).foregroundStyle(.white))")
            }
            .font(.subheadline).foregroundStyle(Color.rose).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func detail(_ one: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(one.0).font(.footnote).foregroundStyle(Color.rose)
            Text(one.1).font(.headline)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What a boarding pass says about the traveller and the trip, as far as RAM's roster knows it. It has no gate and no seat.
    static func details(_ next: Next, me: String) -> [(String, String)] {
        let crew = next.flight?.crew ?? next.duty.crew
        var found: [(String, String)] = []
        if let mine = crew.first(where: { $0.id == me }) {
            found += [("Name", mine.name), ("Position", next.flight?.passenger == true ? "Passenger" : mine.role)]
        }
        if let pilot = crew.first(where: { $0.isPilot && $0.id != me }) { found.append((pilot.role, pilot.name)) }
        if let flight = next.flight {
            if !flight.aircraft.isEmpty { found.append(("Type", flight.aircraft)) }
            if let stay = next.duty.steps.first(where: { $0.start >= flight.end }), stay.kind == .layover { found.append(("Layover", "\(stay.from), \(hm(stay.minutes))")) }
            if !flight.status.isEmpty { found.append(("Status", flight.status)) }
        }
        return found
    }

    private var facts: [(String, String)] {
        if duty.allDay { return [("Starts", Times.short(Day(duty.start, .gmt)))] }
        guard let flight = next.flight else { return [("From", times.time(duty.start)), ("To", times.time(duty.end)), ("Length", hm(Int(duty.end.timeIntervalSince(duty.start) / 60)))] }
        let home = duty.flights.last { !$0.cancelled }?.end ?? duty.end, last = times.day(home)
        return [("Report", times.time(duty.report)), ("Block", hm(flight.block)), ("Aircraft", flight.tail.isEmpty ? "–" : flight.tail),
                ("Back", last == times.day(flight.start) ? times.time(home) : Times.short(last))]
    }

    /// The line where the stub would be torn off, with a notch on each side.
    private var tear: some View {
        Path { p in
            p.move(to: CGPoint(x: 14, y: 1))
            p.addLine(to: CGPoint(x: 2000, y: 1))
        }
        .stroke(Color.rose, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
        .frame(height: 2)
        .overlay {
            HStack {
                Circle().fill(Color.base).frame(width: 22, height: 22).offset(x: -11)
                Spacer()
                Circle().fill(Color.base).frame(width: 22, height: 22).offset(x: 11)
            }
        }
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
        if let latest = store.news.first {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.left.arrow.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.amberText).frame(width: 38, height: 38).background(Color.amberCard, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.news.count == 1 ? headline(latest) : "\(store.news.count) roster changes").font(.headline)
                        Text(store.news.count == 1 ? "\(Times.long(times.day(latest.date))), changed \(ago(latest.seen, from: now))" : "The latest \(ago(latest.seen, from: now))").font(.subheadline).foregroundStyle(.secondary)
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

    private var label: String {
        if isToday { return "Today" }
        guard let first = row.days.first, let last = row.days.last, first != last else { return Times.short(row.days[0]) }
        return "\(first.day) – \(last.day)"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).font(.subheadline.weight(isToday ? .semibold : .regular)).foregroundStyle(isToday ? Color.brandText : .secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: side, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(row.entries, id: \.self) { entry in
                    if let duty = entry.duty {
                        Button { open(duty) } label: { EntryView(entry: entry, mark: marks[entry.key]) }.buttonStyle(.plain)
                            .background { if duty == chosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.brand.opacity(0.1)).padding(.horizontal, -8).padding(.vertical, -6) } }
                            .accessibilityAddTraits(duty == chosen ? .isSelected : [])
                    } else {
                        EntryView(entry: entry)
                    }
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
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.fontWeight(.medium).strikethrough(entry.cancelled).lineLimit(2)
                    if !entry.note.isEmpty { Text(entry.note).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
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

    /// Label in the calendar: its background and its words.
    var label: (back: SwiftUI.Color, words: SwiftUI.Color) {
        switch self {
        case .flight: (.brand, .white)
        case .layover: (.seaCard, .seaText)
        case .standby: (.amberCard, .amberText)
        case .training: (.violetCard, .violetText)
        case .medical, .other, .free: (.tile, .primary)
        }
    }
}

extension Color {
    static let aircraftGrey = Color(uiColor: .systemGray)
}

import SwiftUI

/// Everything about one duty: the route on red, then the timeline, the weather and the crew.
struct DutyPage: View {
    enum Extra: Identifiable, Hashable {
        case wake, family, colleague(String)
        var id: Self { self }
    }

    @Environment(RosterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: String
    let times: Times
    @State private var extra: Extra?
    @State private var weather: [String: Metar] = [:]
    @AppStorage("ready") private var ready = 50
    @AppStorage("travel") private var travel = 50

    private var duty: Duty? { store.roster?.duties.first { $0.id == id } }

    var body: some View {
        if let duty { page(duty) } else {
            // A refresh can take a duty away while its page is open.
            SheetPage(title: "This duty is gone") {
                Text("RAM removed it from your roster.").foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }
    }

    private func page(_ duty: Duty) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header(duty)
                VStack(alignment: .leading, spacing: 0) { details(duty) }
                    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 32)
                    .frame(maxWidth: 700).frame(maxWidth: .infinity)
                    .background(Color.base, in: UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
            }
        }
        .background { VStack(spacing: 0) { Color.brand; Color.base }.ignoresSafeArea() }
        .pinnedBar(over: .brand) {
            HStack {
                Color.clear.frame(width: 46, height: 46)
                Spacer()
                Text(dates(duty)).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline).foregroundStyle(Color.brand).frame(width: 46, height: 46).background(.white, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("Close")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
        }
        .presentationBackground(Color.brand)
        .tint(Color.brandText)
        .sheet(item: $extra) { extra in
            switch extra {
            case .wake: WakePage(duty: duty)
            case .family: FamilyPage(duty: duty)
            case .colleague(let name): ColleaguesPage(times: times, search: name)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: extra) { _, new in new != nil }
        .task(id: airports(duty)) { weather = await Weather.latest(airports(duty).compactMap(Airports.icao)) }
    }

    private func dates(_ duty: Duty) -> String {
        let zone = duty.allDay ? TimeZone.gmt : times.zone
        let first = Day(duty.start, zone), last = max(first, Day(duty.end.addingTimeInterval(-1), zone))
        if first == last { return Times.full(first) }
        return first.month == last.month ? "\(first.day) to \(Times.full(last))" : "\(Times.full(first)) to \(Times.full(last))"
    }

    // MARK: Red part

    @ViewBuilder private func header(_ duty: Duty) -> some View {
        let flights = duty.flights.filter { !$0.cancelled }
        VStack(spacing: 4) {
            if let first = flights.first {
                RouteArc().frame(height: 84).padding(.horizontal, 26)
                HStack(alignment: .top) {
                    place(first.from, .leading)
                    Spacer()
                    VStack(spacing: 1) {
                        Text(flights.count == 1 ? "1 flight" : "\(flights.count) flights")
                        Text("\(hm(flights.map(\.block).reduce(0, +))) block")
                    }
                    .font(.subheadline).foregroundStyle(Color.rose).padding(.top, 6)
                    Spacer()
                    place(duty.destination, .trailing)
                }
            } else {
                Text(duty.title).font(.largeTitle.weight(.bold)).multilineTextAlignment(.center)
                if !duty.allDay { Text("\(times.span(duty.start, duty.end))\(times.isUTC ? " UTC" : "")").font(.title3).foregroundStyle(Color.rose) }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 18)
        .frame(maxWidth: 700)
        .accessibilityElement(children: .combine)
    }

    private func place(_ code: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(code).font(.system(size: 38, weight: .bold)).tracking(-1)
            Text(Airports.city(code)).font(.subheadline).foregroundStyle(Color.rose)
        }
    }

    // MARK: Light part

    @ViewBuilder private func details(_ duty: Duty) -> some View {
        HStack(spacing: 10) {
            if duty.mustReport, duty.report > Now.date {
                action("Wake up", Times(utc: false).time(WakePlan(report: duty.report, ready: ready, travel: travel).wake), "alarm") { extra = .wake }
            }
            action("Family", "Send times", "bubble.left") { extra = .family }
        }
        .padding(.bottom, 12)

        if !duty.steps.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(duty.steps.enumerated()), id: \.offset) { n, step in
                        StepView(step: step, before: n > 0 ? duty.steps[n - 1] : nil, isLast: n == duty.steps.count - 1, times: times, title: duty.title, mark: store.marks[step.key])
                    }
                }
                .padding(18)
            }
        }
        let places = airports(duty).filter { weather[Airports.icao($0) ?? ""] != nil }
        if !places.isEmpty {
            Heading(title: "Weather now")
            Card {
                ForEach(places, id: \.self) { code in
                    if let metar = weather[Airports.icao(code) ?? ""] { WeatherLine(code: code, metar: metar) }
                    if code != places.last { Line() }
                }
            }
            Text("From aviationweather.gov").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 8)
        }
        ForEach(crews(duty), id: \.title) { crew in
            Heading(title: "Crew", note: crew.title)
            Card {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), alignment: .top)], spacing: 14) {
                    ForEach(crew.mates) { mate in
                        let isMe = mate.id == store.roster?.crewId
                        Button { extra = .colleague(mate.name) } label: { MateView(mate: mate, isMe: isMe) }.buttonStyle(.plain).disabled(isMe)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 14)
            }
        }
    }

    private func action(_ name: String, _ value: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.brandText)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.footnote).foregroundStyle(.secondary)
                    Text(value).font(.headline)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 58)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private func airports(_ duty: Duty) -> [String] {
        duty.flights.filter { !$0.cancelled }.flatMap { [$0.from, $0.to] }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Flights with the same people share one card.
    private func crews(_ duty: Duty) -> [(title: String, mates: [Mate])] {
        let order = ["CDB", "OPL", "CC", "CA"]
        var found: [(title: String, mates: [Mate])] = []
        for flight in duty.flights where !flight.crew.isEmpty && !flight.cancelled {
            let mates = flight.crew.enumerated().sorted { (order.firstIndex(of: $0.element.position) ?? 9, $0.offset) < (order.firstIndex(of: $1.element.position) ?? 9, $1.offset) }.map(\.element)
            if let n = found.firstIndex(where: { Set($0.mates) == Set(mates) }) { found[n].title += ", \(flight.number)" } else { found.append((flight.number, mates)) }
        }
        return found
    }
}

/// The dotted path between two cities, with a plane at the top.
struct RouteArc: View {
    var body: some View {
        GeometryReader { geo in
            let left = CGPoint(x: 6, y: geo.size.height - 8), right = CGPoint(x: geo.size.width - 6, y: geo.size.height - 8)
            let middle = CGPoint(x: geo.size.width / 2, y: -geo.size.height * 0.62)
            Path { p in
                p.move(to: left)
                p.addQuadCurve(to: right, control: middle)
            }
            .stroke(Color.rose, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 9]))
            ForEach([left.x, right.x], id: \.self) { Circle().fill(.white).frame(width: 12, height: 12).position(x: $0, y: left.y) }
            // Half way along the curve.
            Image(systemName: "airplane").font(.title).background { Circle().fill(Color.brand).frame(width: 46, height: 46) }
                .position(x: geo.size.width / 2, y: (left.y + middle.y) / 2)
        }
        .accessibilityHidden(true)
    }
}

/// One moment of the timeline.
struct StepView: View {
    let step: Step
    let before: Step?
    let isLast: Bool
    let times: Times
    let title: String
    var mark: String?
    @ScaledMetric(relativeTo: .body) private var side = 52

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(times.time(step.start)).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(width: side, alignment: .leading)
            VStack(spacing: 5) {
                Dot(color: color, hollow: [.layover, .report, .debrief].contains(step.kind)).padding(.top, 7)
                if !isLast { Capsule().fill(Color.primary.opacity(0.13)).frame(width: 2).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.semibold).strikethrough(step.cancelled)
                ForEach(notes, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
                if step.cancelled { Badge(text: "Cancelled").padding(.top, 3) } else if let mark { Badge(text: mark).padding(.top, 3) }
            }
            .padding(.bottom, isLast ? 0 : 16)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch step.kind {
        case .flight: .brand
        case .layover: .sea
        case .report, .debrief: .quiet
        case .ground, .transport: .violet
        }
    }

    private var name: String {
        switch step.kind {
        case .report: "Report at \(step.from)"
        case .flight: "\(step.number) to \(step.to)"
        case .layover: "Layover \(step.from), \(hm(step.minutes))"
        case .debrief: "End of duty at \(step.from)"
        case .transport: "\(step.label.isEmpty ? "Transport" : step.label) to \(step.to)"
        case .ground: step.label.isEmpty ? title : step.label
        }
    }

    private var notes: [String] {
        var notes: [String] = []
        // The date when the day changes, and the time on the phone for a report written in UTC.
        if let before, times.day(before.start) != times.day(step.start) { notes.append(Times.long(times.day(step.start))) }
        switch step.kind {
        case .report:
            let phone = Times(utc: false).time(step.start)
            if phone != times.time(step.start) { notes.append("\(phone) on your phone") }
        case .flight:
            notes.append(["Lands \(times.time(step.end))", step.aircraft, step.tail].filter { !$0.isEmpty }.joined(separator: ", "))
            if step.passenger { notes.append("As a passenger") }
            if !step.status.isEmpty { notes.append(step.status) }
        case .layover:
            if !step.hotel.isEmpty { notes.append(step.hotel) }
        case .ground, .transport: notes.append("Until \(times.time(step.end))")
        case .debrief: break
        }
        return notes
    }
}

struct WeatherLine: View {
    let code: String
    let metar: Metar

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(code).font(.headline).frame(minWidth: 44, alignment: .leading)
                Text(metar.summary).font(.subheadline)
                Spacer(minLength: 0)
                if let degrees = metar.temperature { Text("\(degrees)°").font(.title3.weight(.bold)) }
            }
            Text(metar.raw).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if let time = metar.time, Now.date.timeIntervalSince(time) > 90 * 60 { Badge(text: "Old report, \(ago(time, from: Now.date))") }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

struct MateView: View {
    let mate: Mate
    var isMe = false

    var body: some View {
        VStack(spacing: 0) {
            Avatar(text: isMe ? "Me" : mate.initials, red: mate.position == "CDB").padding(.bottom, 6)
            Text(isMe ? "You" : mate.first).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            Text(mate.role).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMe ? "You, \(mate.role)" : "\(mate.name), \(mate.role)")
    }
}

struct Avatar: View {
    let text: String
    var red = false

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(red ? Color.white : .primary).frame(width: 48, height: 48).background(red ? Color.brand : .tile, in: Circle())
    }
}

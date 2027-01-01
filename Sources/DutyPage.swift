import SwiftUI

/// Everything about one duty: the route, then the timeline, the weather and the crew.
struct DutyPage: View {
    enum Extra: Identifiable, Hashable {
        case wake, family, colleague(Mate)
        var id: Self { self }
    }

    @Environment(RosterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let id: String
    let times: Times
    /// On the right of an iPad there is nothing to close, and the red card on the left already draws the route.
    var inPane = false
    @State private var extra: Extra?
    @State private var weather: [String: Metar] = [:]
    @AppStorage("ready") private var ready = 50
    @AppStorage("travel") private var travel = 50
    @AppStorage("early") private var early = 10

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
        Group {
            if inPane { pane(duty) } else { sheet(duty) }
        }
        .tint(Color.brandText)
        .sheet(item: $extra) { extra in
            switch extra {
            case .wake: WakePage(duty: duty)
            case .family: FamilyPage(duty: duty)
            case .colleague(let mate): ColleaguePage(mate: mate, times: times)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: extra) { _, new in new != nil }
        .task(id: phase == .active ? airports(duty) : []) {
            // On the right of an iPad a duty stays open for hours, so the weather is asked for again.
            while phase == .active, !Task.isCancelled {
                let latest = await Weather.latest(airports(duty).compactMap(Airports.icao))
                // It comes a moment after the page. The crew under it slides down instead of jumping.
                if !Task.isCancelled, latest != weather { withAnimation(.easeOut(duration: 0.3)) { weather = latest } }
                try? await Task.sleep(for: .seconds(610))
            }
        }
    }

    private func sheet(_ duty: Duty) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header(duty)
                VStack(alignment: .leading, spacing: 0) { details(duty) }.padding(.horizontal, 16).padding(.bottom, 32)
            }
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background { Sky().ignoresSafeArea() }
        .pinnedBar(sky: true) {
            HStack {
                Color.clear.frame(width: 46, height: 46)
                Spacer()
                Text(dates(duty)).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                RoundButton(icon: "xmark", label: "Close") { dismiss() }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
        }
        .presentationBackground(Color.base)
    }

    private func pane(_ duty: Duty) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(duty)).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Text(summary(duty)).font(.subheadline).foregroundStyle(Color.onSky)
                }
                .padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 16)
                details(duty)
            }
            .padding(.leading, 4).padding(.trailing, 16).padding(.top, 6).padding(.bottom, 24)
            .frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    /// "Tuesday 15 December" or "15 to 16 December"
    private func title(_ duty: Duty) -> String {
        let zone = duty.allDay ? TimeZone.gmt : times.zone, first = Day(duty.start, zone)
        return dates(duty) == Times.full(first) ? Times.named(first) : dates(duty)
    }

    /// "CMN → CDG → CMN, 2 flights, 6:15 block"
    private func summary(_ duty: Duty) -> String {
        let flights = duty.flights.filter { !$0.cancelled }
        guard let first = flights.first else { return duty.allDay ? duty.title : "\(duty.title), \(times.span(duty.start, duty.end))\(times.isUTC ? " UTC" : "")" }
        return "\(([first.from] + flights.map(\.to)).joined(separator: " → ")), \(count(flights)), \(block(flights))"
    }

    private func count(_ flights: [Step]) -> String { flights.count == 1 ? "1 flight" : "\(flights.count) flights" }
    private func block(_ flights: [Step]) -> String { "\(hm(flights.map(\.block).reduce(0, +))) block" }

    private func dates(_ duty: Duty) -> String {
        let zone = duty.allDay ? TimeZone.gmt : times.zone
        let first = Day(duty.start, zone), last = max(first, Day(duty.end.addingTimeInterval(-1), zone))
        if first == last { return Times.full(first) }
        return first.month == last.month ? "\(first.day) to \(Times.full(last))" : "\(Times.full(first)) to \(Times.full(last))"
    }

    // MARK: The route

    @ViewBuilder private func header(_ duty: Duty) -> some View {
        let flights = duty.flights.filter { !$0.cancelled }
        VStack(spacing: 4) {
            if let first = flights.first {
                RouteArc(progress: first.progress(Now.date), color: .brandText).frame(height: 84).padding(.horizontal, 26)
                HStack(alignment: .top) {
                    place(first.from, .leading)
                    Spacer()
                    VStack(spacing: 1) {
                        Text(count(flights))
                        Text(block(flights))
                    }
                    .font(.subheadline).foregroundStyle(Color.onSky).padding(.top, 6)
                    Spacer()
                    place(duty.destination, .trailing)
                }
            } else {
                Text(duty.title).font(.custom("Montserrat-ExtraBold", size: 32, relativeTo: .largeTitle)).multilineTextAlignment(.center)
                if !duty.allDay { Text("\(times.span(duty.start, duty.end))\(times.isUTC ? " UTC" : "")").font(.title3).foregroundStyle(Color.onSky) }
            }
        }
        .padding(.horizontal, 22).padding(.top, 4).padding(.bottom, 22)
        .accessibilityElement(children: .combine)
    }

    private func place(_ code: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 0) {
            Text(code).font(.custom("Montserrat-ExtraBold", size: 38, relativeTo: .largeTitle)).tracking(-1)
            Text(Airports.city(code)).font(.subheadline).foregroundStyle(Color.onSky)
        }
    }

    // MARK: The details

    @ViewBuilder private func details(_ duty: Duty) -> some View {
        HStack(spacing: 10) {
            if duty.mustReport, duty.report > Now.date {
                action(here("Wake up, phone's time"), Times(utc: false).time(WakePlan(report: duty.report, ready: ready, travel: travel, early: early).wake), "alarm") { extra = .wake }
            }
            action("Family", "Send times", "bubble.left") { extra = .family }
        }
        .padding(.bottom, 12)

        if !duty.steps.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(duty.steps.enumerated()), id: \.offset) { n, step in
                        StepView(step: step, before: n > 0 ? duty.steps[n - 1] : nil, isLast: n == duty.steps.count - 1, times: times, title: duty.title, color: step.kind == .ground ? Entry(duty, times).color.dot : nil, mark: store.marks[step.key])
                    }
                }
                .padding(18)
            }
        }
        if duty.kind == .standby {
            people(duty)
            if duty.end.addingTimeInterval(Reach.after) > Now.date { PossibleView(duty: duty, times: times) }
        }
        let codes = airports(duty), weather = self.weather.isEmpty ? Weather.kept(codes.compactMap(Airports.icao)) : self.weather
        let places = codes.filter { weather[Airports.icao($0) ?? ""] != nil }
        if !places.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Heading(title: "Weather now")
                Card {
                    ForEach(places, id: \.self) { code in
                        if let metar = weather[Airports.icao(code) ?? ""] { WeatherLine(code: code, metar: metar) }
                        if code != places.last { Line() }
                    }
                }
            }
            // Only once the crew has made room for it, or else the two lie over each other for a moment.
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.25)), removal: .identity))
        }
        if duty.kind != .standby { people(duty) }
    }

    @ViewBuilder private func people(_ duty: Duty) -> some View {
        let groups = crews(duty)
        if groups.isEmpty, duty.kind == .standby || duty.kind == .training {
            Text("RAM's roster names nobody else for this \(duty.kind == .standby ? "reserve" : "session").").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
        }
        ForEach(groups, id: \.title) { crew in
            Heading(title: duty.kind == .standby ? "On reserve with you" : "Crew", note: crew.title)
            Card {
                ForEach(crew.mates) { mate in
                    let isMe = mate.id == store.roster?.crewId
                    Button { extra = .colleague(mate) } label: { MateView(mate: mate, isMe: isMe, tag: crew.tags[mate.id] ?? "", hasNumber: !isMe && store.crew.hasNumber(mate)) }.buttonStyle(.plain).disabled(isMe)
                    if mate.id != crew.mates.last?.id { Line() }
                }
            }
            if crew.mates.contains(where: { $0.id != store.roster?.crewId && store.crew.hasNumber($0) }) {
                Text("A red phone means you can reach this person.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 10)
            }
        }
    }

    private func action(_ name: String, _ value: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.brandText)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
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
    private func crews(_ duty: Duty) -> [(title: String, mates: [Mate], tags: [String: String])] {
        let order = ["CDB", "OPL", "FO", "EP", "EF", "CC", "CA"], me = store.roster?.crewId
        func sorted(_ crew: [Mate]) -> [Mate] {
            crew.enumerated().sorted { (order.firstIndex(of: $0.element.position) ?? 9, $0.offset) < (order.firstIndex(of: $1.element.position) ?? 9, $1.offset) }.map(\.element)
        }
        var found: [(title: String, mates: [Mate], tags: [String: String])] = []
        for flight in duty.flights where !flight.crew.isEmpty && !flight.cancelled {
            let mates = sorted(flight.crew), tags = flight.tags ?? [:]
            if let n = found.firstIndex(where: { Set($0.mates) == Set(mates) && $0.tags == tags }) { found[n].title += ", \(flight.number)" } else { found.append((flight.number, mates, tags)) }
        }
        if duty.flights.isEmpty, duty.crew.contains(where: { $0.id != me }) { found.append(("", sorted(duty.crew.filter { duty.kind != .standby || $0.id != me }), [:])) }
        return found
    }
}

/// One moment of the timeline.
struct StepView: View {
    let step: Step
    let before: Step?
    let isLast: Bool
    let times: Times
    let title: String
    /// The colour of the duty in the planning, for what is not a flight.
    var color: Color?
    var mark: String?
    @ScaledMetric(relativeTo: .body) private var side = 52

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(times.time(step.start)).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(width: side, alignment: .leading)
            VStack(spacing: 5) {
                Dot(color: dot, hollow: [.layover, .report, .debrief].contains(step.kind)).padding(.top, 7)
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

    private var dot: Color {
        if let color { return color }
        return switch step.kind {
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
            if phone != times.time(step.start) { notes.append(here("\(phone) on your phone")) }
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

/// One line of the crew: the name with the matricule under it, then the position. Pilots stand out.
struct MateView: View {
    let mate: Mate
    var isMe = false
    var tag = ""
    var hasNumber = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(isMe ? "You" : mate.name).fontWeight(mate.isPilot || mate.position == "EF" ? .semibold : .regular).lineLimit(2)
                if !mate.id.isEmpty { Text(mate.id).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).accessibilityLabel("Matricule \(mate.id)") }
            }
            Spacer(minLength: 8)
            if !tag.isEmpty { Badge(text: tag, calm: tag == "Instructor").fixedSize() }
            if hasNumber { Image(systemName: "phone.fill").font(.subheadline).foregroundStyle(Color.brandText).accessibilityLabel("Has a number") }
            Text(mate.role).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).opacity(isMe ? 0 : 1).accessibilityHidden(true)
        }
        .row()
        .accessibilityElement(children: .combine)
    }
}

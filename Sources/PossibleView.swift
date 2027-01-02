import SwiftUI

/// The flights you could be called for during a reserve, each with the people of your own side: pilots or cabin crew.
struct PossibleView: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let duty: Duty
    let times: Times
    @State private var open: String?
    /// A tap on refresh has not been answered yet.
    @State private var waiting = false
    @State private var onlyMissing = false
    /// Goes up with every tap on refresh.
    @State private var taps = 0
    @State private var answered = 0
    @State private var mark: RefreshIcon.Mark?

    var body: some View {
        let reach = store.reach, key = PossibleFlights.key(duty), look = store.possible.looks[key], problem = store.possible.problems[key] ?? (store.problem == .needsYou ? .needsYou : nil)
        let all = reach.flights(look?.flights ?? [], for: duty, now: Now.date), known = all.filter { look?.crews[$0.id] != nil }.count
        let asking = waiting || store.possible.busy[key, default: 0] > 0
        let canMiss = !reach.seat.isEmpty && !reach.isCabin
        let flights = canMiss && onlyMissing ? all.filter { look?.crews[$0.id].map(reach.misses) ?? false } : all
        VStack(alignment: .leading, spacing: 0) {
            Heading(title: "Possible flights", note: reach.words.isEmpty ? "" : "For you: \(reach.words)") {
                // Only the room for the icon. The icon lies over the line, so whatever it shows, nothing below moves.
                Color.clear.frame(width: 44, height: 1)
            }
            .overlay(alignment: .bottomTrailing) {
                Button { taps += 1 } label: {
                    RefreshIcon(busy: asking, mark: mark).frame(width: 21, height: 21).frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(.plain).allowsHitTesting(!asking).padding(.bottom, 2)
                .accessibilityLabel(asking ? "Refreshing flights" : "Refresh flights")
                .accessibilityValue(mark == .check ? "Up to date" : mark == .cross ? "Not refreshed" : "")
            }
            if canMiss, !all.isEmpty {
                GlassSwitch(options: [false, true], selection: $onlyMissing) { $0 ? "Without \(reach.seat)" : "All" }.accessibilityLabel("Flights to show").padding(.bottom, 12)
            }
            if !flights.isEmpty {
                Card {
                    ForEach(flights) { flight in
                        line(flight, look?.crews[flight.id], reach)
                        if flight.id != flights.last?.id { Line() }
                    }
                }
            }
            Group {
                if let problem {
                    Text(words(problem) + (look.map { " These results are from \(stamp($0.at))." } ?? ""))
                } else if look == nil {
                    Text(asking ? "Looking for flights…" : "The flights are not loaded yet.")
                } else if known < all.count, asking, !reach.seat.isEmpty {
                    Text("Crews read: \(known) of \(all.count)")
                } else if flights.isEmpty, !all.isEmpty {
                    Text("No flight without \(reach.seat == "FO" ? "an" : "a") \(reach.seat) in these hours, as far as RAM shows its crews.")
                } else if flights.isEmpty {
                    Text("RAM's timetable shows no flight for you in these hours.")
                } else {
                    Text("You could be called for these, up to 1 h 45 after your reserve. It is not a prediction." + (look.map { " Updated \(stamp($0.at))." } ?? ""))
                }
            }
            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 10)
        }
        .sensoryFeedback(.selection, trigger: open)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .task(id: phase == .active ? "\(key) \(taps)" : "") {
            // While the page is open it looks by itself. Only what has become old is asked for.
            while phase == .active, !Task.isCancelled {
                await ask()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func ask() async {
        let byHand = taps != answered, tap = taps
        if byHand { (waiting, mark) = (true, nil) }
        let worked = await store.lookForFlights(duty, again: byHand)
        // A newer look has taken over, or the page was left.
        guard !Task.isCancelled else { return }
        (waiting, answered) = (false, tap)
        guard byHand else { return }
        mark = worked ? .check : .cross
        try? await Task.sleep(for: .seconds(2))
        mark = nil
    }

    private func stamp(_ date: Date) -> String {
        let day = Day(date, times.zone)
        return (day == Day(Now.date, times.zone) ? "" : "\(Times.short(day)), ") + times.time(date)
    }

    private func words(_ problem: PortalError) -> String {
        switch problem {
        case .offline, .slow: "No answer from RAM. Check your connection."
        case .unavailable: "RAM's site is not available right now."
        case .needsYou, .signedOut, .refused: "RAM asks you to sign in again. Refresh your roster first."
        default: "RAM's reports could not be read (step \(store.possible.step) of 3)."
        }
    }

    private func line(_ flight: OpenFlight, _ crew: PossibleFlights.Crew?, _ reach: Reach) -> some View {
        let isOpen = open == flight.id, people = crew?.seats ?? []
        let isTraining = !reach.isCabin && people.filter { $0.mate.role == "FO" }.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.25)) { open = isOpen ? nil : flight.id } } label: {
                HStack(alignment: .top, spacing: 12) {
                    Text(times.time(flight.start)).fontWeight(.semibold).monospacedDigit()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(flight.from) → \(flight.to)").fontWeight(.semibold)
                        Text("\(flight.carrier) \(flight.number), \(flight.aircraft), lands \(times.time(flight.end))").font(.footnote).foregroundStyle(.secondary)
                        if !isOpen, let crew { summary(crew, reach) }
                        if isTraining { Badge(text: "2 FOs, maybe training").padding(.top, 2) }
                    }
                    Spacer(minLength: 0)
                    if !people.isEmpty {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)).padding(.top, 4).accessibilityHidden(true)
                    }
                }
                .row()
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            // Not switched off while there is no crew: that would grey out a flight which is just as possible.
            .allowsHitTesting(!people.isEmpty)
            .accessibilityValue(people.isEmpty ? "" : isOpen ? "Open" : "Closed")
            if isOpen {
                ForEach(people) { seat in
                    Line()
                    HStack(spacing: 12) {
                        Text(seat.mate.role).font(.subheadline.weight(.semibold)).frame(minWidth: 38, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(seat.mate.name)
                            Text(seat.mate.id).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).accessibilityLabel("Matricule \(seat.mate.id)")
                        }
                        Spacer(minLength: 8)
                        if !seat.tag.isEmpty { Badge(text: seat.tag) }
                    }
                    .row()
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Who has your seat now. Several cabin crew share a seat name, so they are only counted.
    @ViewBuilder private func summary(_ crew: PossibleFlights.Crew, _ reach: Reach) -> some View {
        let same = reach.sameSeat(crew.seats)
        if crew.isUnknown {
            Text("No crew shown yet").font(.footnote).foregroundStyle(.secondary)
        } else if reach.isCabin {
            Text("\(same.count) \(reach.seat) listed").font(.footnote).foregroundStyle(.secondary)
        } else if same.isEmpty {
            Text("No \(reach.seat) listed").font(.footnote.weight(.semibold)).foregroundStyle(Color.brandText)
        } else {
            ForEach(same) { seat in
                HStack(spacing: 6) {
                    Text("\(reach.seat) \(seat.mate.name)").font(.footnote).foregroundStyle(.secondary)
                    if !seat.tag.isEmpty { Badge(text: seat.tag) }
                }
            }
        }
    }
}

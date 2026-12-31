import SwiftUI

struct CalendarPage: View {
    @Environment(RosterStore.self) private var store
    @Binding var month: Month
    let times: Times
    var side: Side?
    let open: (Sheet) -> Void
    @State private var picked: Day?
    @State private var refused = false
    @State private var asksToRemove = false
    @AppStorage("appleCalendar") private var appleCalendar = false

    private var today: Day { times.day(Now.date) }
    /// The day under the grid: the one touched, or else today, or else the first of the month.
    private var day: Day {
        if let picked, Month(picked) == month { return picked }
        return month == Month(today) ? today : month.first
    }

    var body: some View {
        Columns(side: side, times: times) { ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProblemCard(times: times, open: open)
                if let roster = store.roster {
                    grid(roster)
                    let found = roster.entries(on: day, times).map(\.entry)
                    let known = (roster.firstDay(times) ?? day)...(roster.lastDay(times) ?? day)
                    let row = Row(days: [day], entries: found.isEmpty ? [Entry(color: .free, title: known.contains(day) ? "No duty" : "Nothing in the roster")] : found)
                    Card { RowView(row: row, isToday: day == today, marks: store.marks, chosen: side?.duty) { open(.duty($0)) } }.padding(.top, 12)
                }
                Heading(title: "Share")
                Card {
                    Button { open(.link) } label: {
                        Setting(title: "Share with family", note: "A link they subscribe to on their phone") {
                            Image(systemName: "square.and.arrow.up").font(.title3).foregroundStyle(Color.brandText).frame(width: 44, height: 44)
                        }
                    }
                    .buttonStyle(.plain)
                    Line()
                    Setting(title: here("Add to iPhone Calendar"), note: "Flights with aircraft and crew, layovers with hotel. Updates with every refresh.") {
                        Toggle(here("Add to iPhone Calendar"), isOn: Binding { appleCalendar } set: { $0 ? add() : (asksToRemove = true) }).labelsHidden().tint(Color.brand)
                            // On the switch, not on the page: an iPad opens the question next to what it belongs to.
                            .confirmationDialog("Remove the Roster calendar?", isPresented: $asksToRemove, titleVisibility: .visible) {
                                Button("Remove it", role: .destructive) {
                                    appleCalendar = false
                                    Task { await AppleCalendar.shared.remove() }
                                }
                                Button("Keep it, stop updating") { appleCalendar = false }
                            } message: { Text("It also disappears from your other devices, and from your family's phones if you share it.") }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .refreshable { await store.refresh() } }
        .background { PageBack(side: side) }
        .pinnedBar(sky: side != nil) { TopBar(month: $month, times: times) }
        .sensoryFeedback(.selection, trigger: picked)
        .alert("Calendar access is off", isPresented: $refused) {
            Button("Open Settings") { openSettings() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Allow full access for Roster. The app uses it only for its own calendar.") }
    }

    private func add() {
        Task {
            guard await AppleCalendar.shared.ask() else { refused = true; return }
            appleCalendar = true
            await store.spread()
        }
    }

    /// On an iPad the day's duty opens at once, on the right.
    private func pick(_ day: Day, _ roster: Roster) {
        picked = day
        if side != nil, let duty = roster.entries(on: day, times).lazy.compactMap(\.entry.duty).first { open(.duty(duty)) }
    }

    private func grid(_ roster: Roster) -> some View {
        let ribbons = roster.ribbons(month, times), band = roster.band(on: day, times)
        let places = [Day?](repeating: nil, count: month.first.weekday) + month.days.map(Optional.some)
        return Card {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { Text($0).font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                }
                .accessibilityHidden(true)
                ForEach(Array(stride(from: 0, to: places.count, by: 7)), id: \.self) { start in
                    let week = Array(places[start..<min(start + 7, places.count)])
                    // A free day has no duty to light up. It gets the circle alone.
                    WeekRow(days: week, ribbons: ribbons.filter { week.contains($0.first) }, today: today, picked: day, lit: band?.color == .free ? nil : band?.key, pick: { pick($0, roster) })
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 14)
            // The seven columns do not grow, so the numbers in them stop growing here.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            let new = month.adding(drag.translation.width < 0 ? 1 : -1)
            let first = Month(min(roster.firstDay(times) ?? today, today)), last = Month(max(roster.lastDay(times) ?? today, today))
            if (first...last).contains(new) { withAnimation(.snappy) { month = new } }
        })
    }
}

/// A week of the calendar. The ribbons lie under the numbers, each drawn in one piece.
private struct WeekRow: View {
    let days: [Day?]
    let ribbons: [Ribbon]
    let today: Day
    let picked: Day
    /// The key of the duty that was touched.
    let lit: String?
    let pick: (Day) -> Void
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 50
    @ScaledMetric(relativeTo: .body) private var circle: CGFloat = 28

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { n in
                if n < days.count, let day = days[n] { cell(day) } else { Color.clear.accessibilityHidden(true) }
            }
        }
        .frame(height: height)
        .background {
            GeometryReader { space in
                let wide = space.size.width / 7
                ForEach(ribbons, id: \.first) { ribbon in
                    RibbonView(ribbon: ribbon, lit: ribbon.key == lit)
                        .frame(width: wide * CGFloat(ribbon.first.days(to: ribbon.last) + 1), height: height)
                        .offset(x: wide * CGFloat(ribbon.first.weekday))
                }
            }
            .accessibilityHidden(true)
        }
        .animation(.snappy(duration: 0.2), value: picked)
    }

    private func cell(_ day: Day) -> some View {
        let ribbon = ribbons.first { $0.first <= day && day <= $0.last }, colors = mark(day, ribbon)
        return Button { pick(day) } label: {
            Text("\(day.day)").font(.body.weight(day == today || day == picked ? .semibold : .regular)).foregroundStyle(colors.number)
                .frame(width: circle, height: circle)
                .background(colors.circle, in: Circle())
                .padding(.top, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Times.long(day))\(ribbon.map { ", \($0.tag)" } ?? "")")
        .accessibilityAddTraits(day == picked ? .isSelected : [])
    }

    /// Today has a red circle and the day you touched a dark one. On a ribbon in its full colour both turn light.
    private func mark(_ day: Day, _ ribbon: Ribbon?) -> (number: Color, circle: Color) {
        guard let ribbon, ribbon.key == lit else {
            if day == today { return (.white, .brand) }
            return day == picked ? (.base, .primary) : (.primary, .clear)
        }
        let full = ribbon.color.full
        if day == today { return (full.back, full.words) }
        // A duty of one day is already marked by its ribbon.
        let alone = ribbon.starts && ribbon.ends && ribbon.first == ribbon.last
        return (full.words, day == picked && !alone ? full.words.opacity(0.24) : .clear)
    }
}

/// A trip or days off: pale, or in its full colour once touched. Round where it begins and ends, nearly straight where it goes on in another week.
private struct RibbonView: View {
    let ribbon: Ribbon
    let lit: Bool

    var body: some View {
        let look = lit ? ribbon.color.full : ribbon.color.label
        let left: CGFloat = ribbon.starts ? 14 : 4, right: CGFloat = ribbon.ends ? 14 : 4
        Text(ribbon.tag).font(.caption2.weight(.semibold)).foregroundStyle(look.words).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 3).padding(.bottom, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .background(look.back, in: UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right, style: .continuous))
            .padding(.leading, ribbon.starts ? 2 : 0).padding(.trailing, ribbon.ends ? 2 : 0)
    }
}

@MainActor func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

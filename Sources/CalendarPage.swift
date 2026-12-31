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
        Card {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) { Text($0).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                }
                .accessibilityHidden(true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 5) {
                    ForEach(0..<month.first.weekday, id: \.self) { _ in Color.clear.frame(height: 1).accessibilityHidden(true) }
                    ForEach(month.days, id: \.self) { cell in
                        Button { pick(cell, roster) } label: { DayCell(day: cell, band: roster.band(on: cell, times), isToday: cell == today, isPicked: cell == day) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 14)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            let new = month.adding(drag.translation.width < 0 ? 1 : -1)
            let first = Month(min(roster.firstDay(times) ?? today, today)), last = Month(max(roster.lastDay(times) ?? today, today))
            if (first...last).contains(new) { withAnimation(.snappy) { month = new } }
        })
    }
}

/// A day with its coloured label. The label of a trip runs on into the next day.
private struct DayCell: View {
    let day: Day
    let band: Band?
    let isToday: Bool
    let isPicked: Bool

    var body: some View {
        VStack(spacing: 3) {
            Text("\(day.day)").font(.body.weight(isToday || isPicked ? .semibold : .regular))
                .foregroundStyle(isPicked ? Color.base : isToday ? Color.brandText : .primary)
                .frame(width: 32, height: 32)
                .background { if isPicked { Circle().fill(Color.primary) } }
            ZStack {
                if let band {
                    let round: CGFloat = 10
                    UnevenRoundedRectangle(topLeadingRadius: band.starts ? round : 0, bottomLeadingRadius: band.starts ? round : 0, bottomTrailingRadius: band.ends ? round : 0, topTrailingRadius: band.ends ? round : 0)
                        .fill(band.color.label.back)
                        .padding(.leading, band.starts ? 2 : 0).padding(.trailing, band.ends ? 2 : 0)
                    // A trip that goes on past Sunday says its name again on Monday.
                    if band.starts || day.weekday == 0 || day.day == 1 { Text(band.tag).font(.caption2.weight(.bold)).foregroundStyle(band.color.label.words).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 4) }
                }
            }
            .frame(height: 20)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Times.long(day))\(band.map { ", \($0.tag)" } ?? "")")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

@MainActor func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

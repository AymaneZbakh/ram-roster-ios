import SwiftUI

// MARK: What changed

struct ChangesPage: View {
    @Environment(RosterStore.self) private var store
    let times: Times
    /// What was new when the page opened, so the dots do not change while reading.
    @State private var fresh: Set<UUID> = []

    var body: some View {
        SheetPage(title: "What changed") {
            let today = times.day(Now.date)
            let recent = store.changes.filter { times.day($0.seen) == today }, older = store.changes.filter { times.day($0.seen) != today }
            if store.changes.isEmpty {
                Card { Text("Nothing has changed since you installed the app.").foregroundStyle(.secondary).row() }.padding(.top, 12)
            }
            list("Today", recent)
            list("Earlier", older)
            Text(here("Times are \(times.isUTC ? "in UTC" : "in your phone's time").")).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 18)
        }
        .onAppear {
            fresh = Set(store.news.map(\.id))
            store.markRead()
        }
    }

    @ViewBuilder private func list(_ title: String, _ changes: [Change]) -> some View {
        if !changes.isEmpty {
            Heading(title: title)
            Card {
                ForEach(changes) { change in
                    ChangeLine(change: change, isNew: fresh.contains(change.id), times: times)
                    if change.id != changes.last?.id { Line() }
                }
            }
        }
    }
}

private struct ChangeLine: View {
    let change: Change
    let isNew: Bool
    let times: Times

    private var color: Color {
        switch change.kind {
        case .added, .month: .sea
        case .removed, .cancelled: .brand
        case .moved, .report, .pilot, .crew, .tail: .amber
        }
    }

    private var detail: Text {
        if change.kind == .month { return Text(change.line(times)) }
        let day = Text("\(Times.short(times.day(change.date))), ")
        if let (old, new) = change.values(times) { return day + Text(old).strikethrough() + Text("  ") + Text(new).fontWeight(.semibold).foregroundColor(.primary) }
        let span = change.new ?? change.old
        let words = [change.route, span.map { times.span($0.start, $0.end) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return day + (change.kind == .added ? Text(words) : Text(words).strikethrough())
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Dot(color: color, hollow: !isNew).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 1) {
                Text(change.title).fontWeight(.semibold)
                detail.font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(ago(change.seen, from: Now.date).replacingOccurrences(of: " ago", with: "")).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Wake-up planner

struct WakePage: View {
    @Environment(RosterStore.self) private var store
    let duty: Duty
    @AppStorage("ready") private var ready = 50
    @AppStorage("travel") private var travel = 50
    @AppStorage("early") private var early = 10
    @AppStorage("remind") private var remind = false
    @State private var refused = false

    var body: some View {
        let plan = WakePlan(report: duty.report, ready: ready, travel: travel, early: early), phone = Times(utc: false)
        let zulu = Times(utc: true), differs = zulu.time(plan.report) != phone.time(plan.report)
        SheetPage(title: "Wake-up planner") {
            // The rest of the app may be in UTC. An alarm set an hour wrong is the one mistake this page must not cause.
            Label(here(phoneClock(at: plan.wake)), systemImage: "clock").font(.subheadline.weight(.semibold))
                .foregroundStyle(differs ? Color.amberText : .secondary)
                .padding(.horizontal, 14).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
                .background(differs ? Color.amberCard : .card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 6)
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Wake up, \(Times.long(phone.day(plan.wake)))").font(.subheadline).foregroundStyle(.secondary)
                    Text(phone.time(plan.wake)).font(.system(size: 46, weight: .bold)).monospacedDigit().contentTransition(.numericText()).accessibilityIdentifier("wake time")
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                Line()
                line("Leave home", phone.time(plan.leave))
                Line()
                line("Arrive at airport", phone.time(plan.arrive))
                Line()
                line("Report\(duty.steps.first.map { " at \($0.from)" } ?? "")", phone.time(plan.report), note: differs ? "\(zulu.time(plan.report)) UTC" : "")
            }
            .padding(.top, 10)
            Card {
                stepper("To get ready", $ready)
                Line()
                stepper("Drive to airport", $travel)
                Line()
                stepper("At airport before report", $early)
                Line()
                Setting(title: "Remind me", note: "At \(phone.time(plan.wake)) and \(phone.time(plan.leave)), and before every duty") {
                    Toggle("Remind me", isOn: Binding { remind } set: { $0 ? allow() : (remind = false) }).labelsHidden().tint(Color.brand)
                }
            }
            .padding(.top, 12)
            Text(here("If a refresh brings a new report time, the reminders move with it. They are notifications, silent when your phone is: keep your usual alarm.")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
        }
        .presentationDetents([.large])
        .onChange(of: [ready, travel, early, remind ? 1 : 0]) { Task { await store.spread() } }
        .alert("Notifications are off", isPresented: $refused) {
            Button("Open Settings") { openSettings() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Allow them for Roster to get reminders.") }
    }

    private func allow() {
        Task { if await Alerts.ask() { remind = true } else { refused = true } }
    }

    private func line(_ name: String, _ value: String, note: String = "") -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer()
            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            Text(value).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
        }
        .padding(.horizontal, 16).padding(.vertical, 12).accessibilityElement(children: .combine)
    }

    private func stepper(_ name: String, _ value: Binding<Int>) -> some View {
        Setting(title: name) {
            Text("\(value.wrappedValue) min").fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
            HStack(spacing: 0) {
                step("minus", "Less, \(name)", value, -5)
                step("plus", "More, \(name)", value, 5)
            }
            .background(Color.tile, in: Capsule())
        }
        .sensoryFeedback(trigger: value.wrappedValue) { old, new in new > old ? .increase : .decrease }
    }

    private func step(_ icon: String, _ label: String, _ value: Binding<Int>, _ by: Int) -> some View {
        Button { withAnimation(.snappy) { value.wrappedValue = min(240, max(0, value.wrappedValue + by)) } } label: {
            Image(systemName: icon).font(.body.weight(.medium)).frame(width: 46, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

// MARK: Message to family

struct FamilyPage: View {
    let duty: Duty
    @State private var sends = 0
    @State private var showLink = false

    var body: some View {
        let text = Family.message(duty)
        SheetPage(title: "Message to family") {
            Text(text)
                .foregroundStyle(.black)
                .padding(.horizontal, 17).padding(.vertical, 14)
                .background(Color(red: 0.85, green: 0.96, blue: 0.81), in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 7, topTrailingRadius: 22, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 26).padding(.horizontal, 14).padding(.vertical, 20)
                .background(Color.tile, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .padding(.top, 6)
                .accessibilityIdentifier("family text")
            Text("Casablanca time. No flight numbers or crew names.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 12)
            ShareLink(item: text) { RedLabel(text: "Send") }
                .simultaneousGesture(TapGesture().onEnded { sends += 1 })
                .padding(.top, 16)
            Button("Share my calendar link instead") { showLink = true }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).frame(maxWidth: .infinity, minHeight: 48).buttonStyle(.plain).padding(.top, 6)
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.impact(weight: .medium), trigger: sends)
        .sheet(isPresented: $showLink) { LinkPage() }
    }
}

/// The calendar link for the family. The app can make the calendar; only Apple's Calendar app can make its link.
struct LinkPage: View {
    @AppStorage("familyLink") private var link = ""
    @AppStorage("appleCalendar") private var appleCalendar = false
    @State private var sends = 0
    @State private var notInCloud = false

    private var url: URL? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), ["https", "webcal"].contains(url.scheme?.lowercased()), url.host() != nil else { return nil }
        // "webcal" opens the subscribe question directly on an iPhone.
        return URL(string: text.replacingOccurrences(of: "^https", with: "webcal", options: [.regularExpression, .caseInsensitive]))
    }

    var body: some View {
        SheetPage(title: "Share with family") {
            Text("They subscribe once. Their phone then follows your roster by itself.").foregroundStyle(.secondary).padding(.horizontal, 4)
            Heading(title: "Make the link", note: "once")
            Card {
                step(1, here(appleCalendar ? "Add to iPhone Calendar is on" : "Turn on Add to iPhone Calendar"), done: appleCalendar)
                Line()
                step(2, "In Apple's Calendar app, tap Calendars, then the ⓘ next to Roster")
                Line()
                step(3, "Turn on Public Calendar, tap Share Link, then Copy")
                Line()
                step(4, "Paste it here")
            }
            if appleCalendar, notInCloud {
                Text(here("Your Roster calendar is not in iCloud, so Apple's app cannot make a link for it. Turn on Calendars for iCloud in the iPhone's Settings, then turn Add to iPhone Calendar off and on."))
                    .font(.footnote).foregroundStyle(Color.amberText).padding(.horizontal, 4).padding(.top, 10)
            }
            TextField("Paste the link", text: $link)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .padding(.horizontal, 18).frame(minHeight: 52).background(Color.card, in: Capsule()).padding(.top, 12)
            if !link.isEmpty, url == nil { Text("This is not a calendar link. It starts with https or webcal.").font(.footnote).foregroundStyle(Color.brandText).padding(.horizontal, 4).padding(.top, 8) }
            if let url {
                ShareLink(item: url, message: Text("My roster. Open this link on your iPhone and tap Subscribe.")) { RedLabel(text: "Send the link") }
                    .simultaneousGesture(TapGesture().onEnded { sends += 1 })
                    .padding(.top, 16)
            }
            Text("Anyone with the link can see your duties and hotels, and the names and crew numbers of the pilots and the purser. Send it only to people you trust.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: sends)
        .task(id: appleCalendar) {
            guard appleCalendar else { return }
            notInCloud = await !AppleCalendar.shared.isInCloud
        }
    }

    private func step(_ n: Int, _ text: String, done: Bool = false) -> some View {
        HStack(spacing: 12) {
            Group { if done { Image(systemName: "checkmark") } else { Text("\(n)") } }
                .font(.subheadline.weight(.bold)).foregroundStyle(done ? Color.white : .primary).frame(width: 30, height: 30).background(done ? Color.brand : .tile, in: Circle())
            Text(text).font(.subheadline)
        }
        .row()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Hours and limits

struct HoursPage: View {
    @Environment(RosterStore.self) private var store
    let times: Times
    @AppStorage("limit28") private var limit28 = 0
    @AppStorage("limit12") private var limit12 = 0

    var body: some View {
        let now = Now.date, flights = store.allFlights, first = flights.first?.start
        let year = Calendar.gregorian(times.zone).date(byAdding: .month, value: -12, to: now)!, month = now.addingTimeInterval(-28 * 86400)
        SheetPage(title: "Hours and limits") {
            Card {
                bar("Last 28 days", flights.block(from: month, to: now), limit28, since: first, start: month)
                Line()
                bar("Last 12 months", flights.block(from: year, to: now), limit12, since: first, start: year)
            }
            .padding(.top, 6)
            Heading(title: "Your limits")
            Card {
                field("Per 28 days", $limit28)
                Line()
                field("Per 12 months", $limit12)
            }
            Text("Enter the limits from your operations manual. Hours are the block times in your roster, without flights as a passenger. This is an aid, not your official record.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
        }
    }

    private func bar(_ name: String, _ minutes: Int, _ limit: Int, since: Date?, start: Date) -> some View {
        let part = limit > 0 ? min(1, Double(minutes) / Double(limit * 60)) : 0
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                Spacer()
                Text(hm(minutes)).font(.title2.weight(.bold)).monospacedDigit()
                if limit > 0 { Text("of \(limit):00").font(.subheadline).foregroundStyle(.secondary) }
            }
            if limit > 0 {
                GeometryReader { geo in
                    Capsule().fill(Color.tile)
                    Capsule().fill(part >= 0.9 ? Color.brand : part >= 0.7 ? .amber : .sea).frame(width: max(8, geo.size.width * part))
                }
                .frame(height: 8)
                Text(minutes > limit * 60 ? "Over by \(hm(minutes - limit * 60))" : "\(hm(limit * 60 - minutes)) left").font(.footnote).foregroundStyle(minutes > limit * 60 ? Color.brandText : .secondary)
            }
            // The app cannot count what it has never seen.
            if let since, since > start.addingTimeInterval(86400) { Text("Counted since \(Times.dated(times.day(since))) only").font(.footnote).foregroundStyle(Color.amberText) }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    private func field(_ name: String, _ value: Binding<Int>) -> some View {
        Setting(title: name) {
            TextField("Not set", value: Binding<Int?> { value.wrappedValue > 0 ? value.wrappedValue : nil } set: { value.wrappedValue = min(9999, max(0, $0 ?? 0)) }, format: .number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing).fontWeight(.semibold).frame(width: 90).accessibilityLabel(name)
            Text("h").foregroundStyle(.secondary)
        }
    }
}

// MARK: Flying with

struct ColleaguesPage: View {
    @Environment(RosterStore.self) private var store
    let times: Times
    @State var search = ""
    @State private var chosen: Mate?
    @State private var position: String?

    var body: some View {
        let all = Colleague.all(store.allFlights, me: store.roster?.crewId ?? "", now: Now.date)
        let words = search.lowercased().split(separator: " ")
        let groups = Colleague.positions + ["EF", "Other"].filter { group in all.contains { $0.group == group } }
        // First the captains, or whoever there is.
        let shown = position ?? groups.first { group in all.contains { $0.group == group } } ?? "CDB"
        let found = all.filter { one in words.isEmpty ? one.group == shown : words.allSatisfy { one.mate.name.localizedStandardContains($0) || one.mate.id.hasPrefix($0) } }
        SheetPage(title: "Flying with") {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Name of a colleague", text: $search).autocorrectionDisabled().textInputAutocapitalization(.words)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel("Clear")
                }
            }
            .padding(.leading, 18).padding(.trailing, 6).frame(minHeight: 52).background(Color.card, in: Capsule()).padding(.top, 6)
            // A search looks at everybody.
            if words.isEmpty, !all.isEmpty {
                GlassSwitch(options: groups, selection: Binding(get: { shown }, set: { position = $0 })) { $0 }.accessibilityLabel("Position").padding(.top, 12)
            }
            if found.isEmpty {
                Text(all.isEmpty ? "Your roster names no colleague yet." : words.isEmpty ? "No \(shown) in the flights the app has seen." : "Nobody by that name in the flights the app has seen.").foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 18)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(found) { one in
                        Button { chosen = one.mate } label: { line(one) }.buttonStyle(.plain)
                        if one.id != found.last?.id { Line() }
                    }
                }
                .background(Color.card).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)).padding(.top, 12)
            }
            Text(here("Tap a name to call or write. A red phone means you have the number, and it stays after the flight. Past flights are kept from the day you installed the app. Names leave this phone only in the iPhone calendar, if you turned it on.")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 14)
        }
        .sheet(item: $chosen) { ColleaguePage(mate: $0, times: times) }
    }

    private func line(_ one: Colleague) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(one.mate.name).fontWeight(one.mate.isPilot ? .semibold : .regular)
                // Under its button the position would say nothing new.
                Text([search.isEmpty && one.group != "Other" ? "" : one.mate.role, one.mate.id].filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if store.crew.hasNumber(one.mate) { Image(systemName: "phone.fill").foregroundStyle(Color.brandText).accessibilityLabel("Has a number") }
            VStack(alignment: .trailing, spacing: 1) {
                Text(one.next.map { "\(Times.short(times.day($0.start))), \($0.to)" } ?? "Not planned").font(.subheadline.weight(one.next == nil ? .regular : .semibold)).foregroundStyle(one.next == nil ? .secondary : .primary)
                Text(one.flown == 1 ? "1 flight so far" : "\(one.flown) flights so far").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

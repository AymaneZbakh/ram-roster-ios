import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct RAMRosterApp: App {
    @State private var store = RosterStore()

    init() { UNUserNotificationCenter.current().delegate = AlertScreen.shared }

    var body: some Scene {
        WindowGroup { RootView().environment(store) }
            .backgroundTask(.appRefresh(BackgroundLook.id)) {
                await BackgroundLook.plan()
                await store.lookIfOld(seconds: 60)
            }
    }
}

/// The looks iOS grants to a closed app. It decides when: 15 minutes is the soonest, several hours is common.
enum BackgroundLook {
    static let id = "com.zbakh.ramroster.look"

    @MainActor static func plan() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

enum Page: String { case roster, calendar, settings }

enum Appearance: String, CaseIterable {
    case auto, light, dark
    var scheme: ColorScheme? { self == .auto ? nil : self == .dark ? .dark : .light }
    var title: String { self == .auto ? "Automatic" : rawValue.firstUpper }
}

/// The pages that open over the others.
enum Sheet: Identifiable, Hashable {
    case duty(String), changes, hours, colleagues, link, ram, login, watch, card
    var id: Self { self }
}

struct RootView: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var page = Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .roster
    @State private var sheet: Sheet?
    /// The same, until that page has left the screen. iOS can lose a page that is asked for while another one still closes.
    @State private var onScreen: Sheet?
    /// The duty chosen for the right of an iPad.
    @State private var chosen: String?
    @Environment(\.horizontalSizeClass) private var width
    /// A window of iPadOS 26 can be made narrower than two sides need, and still count as wide.
    @State private var hasRoom = true
    @State private var month: Month?
    @AppStorage("appearance") private var appearance = Appearance.auto
    @AppStorage("utc") private var utc = true
    @AppStorage("liveWatch") private var liveWatch = false
    @AppStorage("liveMinutes") private var liveMinutes = 5
    @AppStorage("faceID") private var faceID = false
    @AppStorage("watchOffered") private var offered = false
    @AppStorage("cardOffered") private var cardOffered = false

    var body: some View {
        Group {
            if store.login == nil { SignInPage() } else { tabs }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { hasRoom = $0 }
        .tint(Color.brandText)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .preferredColorScheme(appearance.scheme)
        .modifier(FaceLock())
        .sensoryFeedback(trigger: store.outcome) { _, new in
            switch new.kind {
            case .none: nil
            case .same: .success
            case .changed: .warning
            case .failed: .error
            }
        }
        .task(id: phase) {
            guard phase == .active else {
                if phase == .background, store.login != nil { BackgroundLook.plan() }
                // The lock covers the main pages. A page over them would stay readable, so it closes.
                if phase == .background, faceID { sheet = nil }
                return
            }
            watch()
            // Also when signed out: a card may still have to be taken back.
            Task { await store.crew.sync(store.roster) }
            // The app is open: look every minute.
            while !Task.isCancelled {
                await store.lookIfOld(seconds: 55)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onChange(of: [liveWatch ? liveMinutes : 0, store.login == nil ? 0 : 1]) { watch() }
        .task(id: offer) {
            guard let offer else { return }
            // The roster first, for a moment. Then the offer, once no other page is on the screen.
            repeat { try? await Task.sleep(for: .seconds(1)) } while (sheet ?? onScreen) != nil && !Task.isCancelled
            if !Task.isCancelled { sheet = offer; note("offers \(offer)") }
        }
        .onChange(of: sheet) { _, new in if let new { onScreen = new } }
        // Signed out: the pages are gone, and nobody says that they closed.
        .onChange(of: store.login == nil) { _, out in if out { (sheet, onScreen) = (nil, nil) } }
        .onChange(of: utc) { Task { await store.spread() } }
        .onOpenURL { _ in
            page = .roster
            if let next = store.roster?.next(Now.date) { show(.duty(next.duty.id)) }
        }
    }

    private func watch() {
        if liveWatch, store.login != nil { store.watch.start(every: liveMinutes) } else if store.watch.running || store.watch.denied { store.watch.stop() }
    }

    /// What is offered after signing in, one at a time and once: the live watch, then your contact card, if there is a service to share it and no card of yours yet.
    private var offer: Sheet? {
        guard store.login != nil, store.roster != nil else { return nil }
        if !offered { return .watch }
        // Not before the service has answered: the card of your other device may be there.
        return cardOffered || CrewService.current == nil || !store.crew.hasLooked || store.crew.own != nil ? nil : .card
    }

    /// A page has left the screen.
    private func closed() {
        note("closed \(onScreen.map { "\($0)" } ?? "nothing")")
        // Swiped away counts as "Not now".
        if onScreen == .card { cardOffered = true }
        onScreen = sheet
    }

    /// For the tests: when pages open and close, in the log of the simulated iPhone.
    private func note(_ words: String) {
        #if DEBUG
        NSLog("PAGES \(words)")
        #endif
    }

    /// On an iPad with room for it: the chosen duty, or else the next one.
    private var side: Side? {
        guard isPad, width == .regular, hasRoom else { return nil }
        let still = store.roster?.duties.contains { $0.id == chosen } == true
        return Side(duty: still ? chosen : store.roster?.next(Now.date)?.duty.id)
    }

    private func show(_ new: Sheet) {
        if case .duty(let id) = new, side != nil { chosen = id } else { sheet = new }
    }

    private var tabs: some View {
        let times = Times(utc: utc), shown = Binding { month ?? Month(times.day(Now.date)) } set: { month = $0 }
        return TabView(selection: $page) {
            RosterPage(month: shown, times: times, side: side, open: show)
                .tabItem { Label("Roster", systemImage: "airplane") }.tag(Page.roster)
            CalendarPage(month: shown, times: times, side: side, open: show)
                .tabItem { Label("Calendar", systemImage: "calendar") }.tag(Page.calendar)
            SettingsPage(open: show)
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(Page.settings)
        }
        // As in Ma Paie, an iPad has its menu at the bottom with the words under the icons, like an iPhone.
        .environment(\.horizontalSizeClass, isPad ? .compact : width)
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.selection, trigger: chosen)
        .sensoryFeedback(.impact(weight: .light), trigger: sheet) { _, new in new != nil }
        .sheet(item: $sheet, onDismiss: closed) { sheet in
            Group {
                switch sheet {
                case .duty(let id): DutyPage(id: id, times: times)
                case .changes: ChangesPage(times: times)
                case .hours: HoursPage(times: times)
                case .colleagues: ColleaguesPage(times: times)
                case .link: LinkPage()
                case .ram: RamPage()
                case .login: SignInPage()
                case .watch: WatchPage()
                case .card: ContactCardPage()
                }
            }
            .onAppear { note("shows \(sheet)") }
            // An open sheet ignores a change back to nil, so Automatic asks for the phone's own setting by name.
            .preferredColorScheme(appearance.scheme ?? (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

/// Logo, month and refresh, floating over the page as in Ma Paie.
struct TopBar: View {
    @Environment(RosterStore.self) private var store
    @Binding var month: Month
    let times: Times
    @State private var mark: RefreshIcon.Mark?
    @State private var timer: Task<Void, Never>?

    private var range: ClosedRange<Month> {
        let today = times.day(Now.date), first = store.roster?.firstDay(times) ?? today, last = store.roster?.lastDay(times) ?? today
        return Month(min(first, today))...Month(max(last, today))
    }

    var body: some View {
        HStack(spacing: 12) {
            LogoTile()
            // iPad: the logo on the left, the month in the middle, refresh on the right.
            if isPad { Spacer(minLength: 0) }
            HStack(spacing: 0) {
                arrow("chevron.left", "Previous month", -1)
                // "Dec 2026" where the whole name has no room, as in a narrow window on an iPad.
                ViewThatFits(in: .horizontal) {
                    Text(Times.title(month))
                    Text(Times.brief(month)).minimumScaleFactor(0.6).accessibilityLabel(Times.title(month))
                }
                    .font(.headline).lineLimit(1).frame(maxWidth: .infinity)
                    .contentTransition(.numericText())
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy) { month = Month(times.day(Now.date)) } }
                    .accessibilityAddTraits(.isHeader)
                arrow("chevron.right", "Next month", 1)
            }
            .frame(height: 46)
            .glass(Capsule(), interactive: true)
            .frame(maxWidth: isPad ? 420 : 360)
            Spacer(minLength: 0)
            Button { Task { await store.refresh() } } label: {
                RefreshIcon(busy: store.checking, mark: mark).frame(width: 21, height: 21).frame(width: 46, height: 46).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glass(Circle(), interactive: true)
            .accessibilityLabel(store.checking ? "Refreshing" : "Refresh")
            .accessibilityValue(mark == .check ? "Up to date" : mark == .cross ? "Not refreshed" : "")
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
        .besideWindowButtons()
        .sensoryFeedback(.selection, trigger: month)
        .onChange(of: store.outcome) { _, new in
            timer?.cancel()
            switch new.kind {
            case .none: mark = nil
            case .same, .changed: mark = .check
            case .failed: mark = .cross
            }
            timer = Task {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { mark = nil }
            }
        }
    }

    private func arrow(_ icon: String, _ label: String, _ step: Int) -> some View {
        let there = range.contains(month.adding(step))
        return Button { withAnimation(.snappy) { month = month.adding(step) } } label: {
            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 46, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!there)
        .opacity(there ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

/// Says why the roster could not be refreshed, and what to do. The saved roster stays below it.
struct ProblemCard: View {
    @Environment(RosterStore.self) private var store
    let times: Times
    let open: (Sheet) -> Void

    var body: some View {
        if let problem = store.problem {
            HStack(spacing: 12) {
                Image(systemName: icon(problem)).font(.body.weight(.semibold)).foregroundStyle(Color.amberText).frame(width: 38, height: 38).background(Color.amberCard, in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(problem.title).font(.headline)
                    Text(problem.advice(since)).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if case .refused = problem { action("Sign in") { open(.login) } }
                if problem == .needsYou { action("Continue") { open(.ram) } }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.bottom, 12)
        }
    }

    private var since: String {
        guard let checked = store.checked else { return "" }
        return "This roster is from \(times.day(checked) == times.day(Now.date) ? "" : Times.short(times.day(checked)) + ", ")\(times.time(checked))\(times.isUTC ? " UTC" : "")."
    }

    private func icon(_ problem: PortalError) -> String {
        switch problem {
        case .offline, .slow: "wifi.slash"
        case .refused, .signedOut, .needsYou: "person.badge.key"
        default: "exclamationmark.triangle"
        }
    }

    private func action(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).padding(.horizontal, 14).frame(minHeight: 44).background(Color.tile, in: Capsule()).buttonStyle(.plain)
    }
}

extension PortalError {
    var title: String {
        switch self {
        case .offline: "No connection"
        case .slow: "RAM is slow to answer"
        case .unavailable: "RAM's site is down"
        case .refused: "RAM refused this login"
        case .signedOut: "You are signed out"
        case .needsYou: "RAM asks for one more step"
        case .unreadable: "RAM's answer is not a roster"
        case .empty: "RAM sent an empty roster"
        }
    }

    func advice(_ since: String) -> String {
        switch self {
        case .refused(let words): words.isEmpty ? "It will not be sent again. Sign in with the new password." : words
        case .needsYou: "Finish signing in on RAM's own page."
        default: since.isEmpty ? "Try again in a moment." : since
        }
    }
}

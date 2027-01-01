import SwiftUI

struct SettingsPage: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let open: (Sheet) -> Void
    @AppStorage("utc") private var utc = true
    @AppStorage("alerts") private var alerts = true
    @AppStorage("liveWatch") private var liveWatch = false
    @AppStorage("liveMinutes") private var liveMinutes = 5
    @AppStorage("countdown") private var countdown = true
    @AppStorage("faceID") private var faceID = false
    @AppStorage("appearance") private var appearance = Appearance.auto
    @State private var allowed = true
    @State private var asksToSignOut = false
    @State private var more = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProblemCard(times: Times(utc: utc), open: open).padding(.top, 12)
                Heading(title: "Royal Air Maroc account")
                Card {
                    Setting(title: "Signed in", note: here("Your login stays on this iPhone")) {
                        Button("Sign out") { asksToSignOut = true }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).padding(.horizontal, 16).frame(minHeight: 44).background(Color.tile, in: Capsule()).buttonStyle(.plain)
                            // On the button, not on the page: an iPad opens the question next to what it belongs to.
                            .confirmationDialog("Sign out?", isPresented: $asksToSignOut, titleVisibility: .visible) {
                                Button("Sign out", role: .destructive) { store.signOut() }
                            } message: { Text(here("The saved roster, the changes, the past flights and the numbers of your crew are removed from this iPhone.") + (store.crew.mine?.shares == true ? " Your crew no longer sees your number, unless you also use Roster on another device." : "")) }
                    }
                }
                if CrewService.current != nil { contactCard }
                Heading(title: "Roster changes")
                Card {
                    toggle("Tell me when a duty changes", "A new month, or a duty added, moved or cancelled", $alerts)
                    Line()
                    toggle("Live watch", "Checks every few minutes, even when the app is closed", $liveWatch)
                    if liveWatch {
                        VStack(alignment: .leading, spacing: 10) {
                            GlassSwitch(options: [2, 5, 15], selection: $liveMinutes) { "\($0) min" }.accessibilityLabel("How often")
                            Text(watchState).font(.footnote).foregroundStyle(store.watch.denied ? Color.brandText : .secondary)
                            if store.watch.denied { Button("Open Settings") { openSettings() }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).buttonStyle(.plain).frame(minHeight: 44) }
                        }
                        .padding(.horizontal, 16).padding(.bottom, 14)
                    }
                    if !allowed {
                        Line()
                        Button { openSettings() } label: { Setting(title: "Notifications are off", note: "Tap to allow them, or no alert can reach you") { Image(systemName: "chevron.right").foregroundStyle(.tertiary) } }.buttonStyle(.plain)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Button { withAnimation(.snappy) { more.toggle() } } label: {
                        HStack(spacing: 6) {
                            Text(more ? "Show less" : "Show more details")
                            Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(more ? 180 : 0)).accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.brandText).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if more {
                        Text(here("What Live watch is for: Jeppesen does not tell apps when a roster changes, so the app has to check. With Live watch, a change reaches you within minutes. Without it, iOS decides when the app may check, and that can be hours later.\n\nIt uses more battery. iOS asks for location access, because that is how a closed app stays awake, but your position is never read, saved or sent.\n\nIf you swipe the app away or restart the iPhone, it stops until you open the app again. A notification tells you."))
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).transition(.opacity)
                    }
                }
                .padding(.horizontal, 20)
                .sensoryFeedback(.selection, trigger: more)
                Heading(title: "Times")
                GlassSwitch(options: [true, false], selection: $utc) { $0 ? "UTC" : here("My phone's time") }.accessibilityLabel("Times")
                Heading(title: "Lock Screen and privacy")
                Card {
                    toggle("Countdown to report", "On the Lock Screen, from 3 hours before", $countdown)
                    Line()
                    toggle("Lock with Face ID", "", $faceID)
                }
                Text("To see your next duty on the Lock Screen: hold it, tap Customize, tap under the clock, and choose Roster. There is a round widget, a wide one, and one line above the clock.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.top, 10)
                Heading(title: "Appearance")
                GlassSwitch(options: Appearance.allCases, selection: $appearance) { $0.title }.accessibilityLabel("Appearance")
                about
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(Color.base)
        .pinnedBar {
            Text("Settings").font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
                // In line with the cards, which stay in the middle of an iPad.
                .frame(maxWidth: 700).frame(maxWidth: .infinity).besideWindowButtons()
        }
        .task(id: phase) { allowed = await Alerts.areAllowed() }
        .onChange(of: countdown) { Task { await store.spread() } }
        .onChange(of: liveWatch) { _, on in
            // Finding a change is no use if the phone may not say so.
            guard on else { return }
            alerts = true
            Task {
                _ = await Alerts.ask()
                allowed = await Alerts.areAllowed()
            }
        }
        .sensoryFeedback(trigger: store.watch.running) { _, on in on ? .start : .stop }
    }

    @ViewBuilder private var contactCard: some View {
        Heading(title: "Crew")
        Card {
            Button { open(.card) } label: {
                Setting(title: "Your contact card", note: cardState) { Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true) }
            }
            .buttonStyle(.plain)
        }
    }

    private var cardState: String {
        if store.crew.waits { return "Your last change is sent when you are online" }
        guard let mine = store.crew.mine else { return "Add your phone number, so your crew can reach you" }
        return (mine.card.phone?.shown ?? "") + (mine.shares ? ", shared with your crew" : ", not shared")
    }

    private var watchState: String {
        if store.watch.denied { return "Location access is off for this app, so Live watch cannot run." }
        guard store.watch.running else { return "Starting" }
        return store.checked.map { "Watching. Last look \(ago($0, from: Now.date))." } ?? "Watching."
    }

    private func toggle(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        Setting(title: title, note: note) { Toggle(title, isOn: value).labelsHidden().tint(Color.brand) }
    }

    private var about: some View {
        VStack(spacing: 4) {
            Text("Roster \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""), by Aymane ZBAKH")
            if SharedBox.url == nil { Text("The widget cannot read the roster with this installation.").foregroundStyle(Color.amberText) }
        }
        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 24)
    }
}

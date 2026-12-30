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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProblemCard(times: Times(utc: utc), open: open).padding(.top, 12)
                Heading(title: "Royal Air Maroc account")
                Card {
                    Setting(title: "Signed in", note: "Your login stays on this iPhone") {
                        Button("Sign out") { asksToSignOut = true }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).padding(.horizontal, 16).frame(minHeight: 44).background(Color.tile, in: Capsule()).buttonStyle(.plain)
                    }
                }
                Heading(title: "Roster changes")
                Card {
                    toggle("Tell me when a duty changes", "Added, moved or cancelled", $alerts)
                    Line()
                    toggle("Live watch", "Looks for changes every few minutes, even when the app is closed. Uses more battery.", $liveWatch)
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
                Heading(title: "Times")
                GlassSwitch(options: [true, false], selection: $utc) { $0 ? "UTC" : "My phone's time" }.accessibilityLabel("Times")
                Heading(title: "Lock Screen and privacy")
                Card {
                    toggle("Countdown to report", "On the Lock Screen, from 3 hours before", $countdown)
                    Line()
                    toggle("Lock with Face ID", "", $faceID)
                }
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
        }
        .task(id: phase) { allowed = await Alerts.areAllowed() }
        .onChange(of: countdown) { Task { await store.spread() } }
        .sensoryFeedback(trigger: store.watch.running) { _, on in on ? .start : .stop }
        .confirmationDialog("Sign out?", isPresented: $asksToSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { store.signOut() }
        } message: { Text("The saved roster, the changes and the past flights are removed from this iPhone.") }
    }

    private var watchState: String {
        if store.watch.denied { return "iOS keeps the app awake only with location access. Your position is never read, saved or sent." }
        guard store.watch.running else { return "Starting" }
        let last = store.checked.map { "Watching. Last look \(ago($0, from: Now.date)). " } ?? "Watching. "
        return last + "iOS shows its location sign, but your position is never read. Closing the app from the app switcher stops the watch, and you get a notification."
    }

    private func toggle(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        Setting(title: title, note: note) { Toggle(title, isOn: value).labelsHidden().tint(Color.brand) }
    }

    private var about: some View {
        VStack(spacing: 4) {
            Text("RAM Roster \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""), by Aymane ZBAKH")
            if SharedBox.url == nil { Text("The widget cannot read the roster with this installation.").foregroundStyle(Color.amberText) }
        }
        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 24)
    }
}

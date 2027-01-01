import SwiftUI

/// Offers Live watch once, right after the first sign-in, and says what it is for before iOS asks anything.
struct WatchPage: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("liveWatch") private var liveWatch = false
    @AppStorage("liveMinutes") private var liveMinutes = 5
    @AppStorage("alerts") private var alerts = true
    @AppStorage("watchOffered") private var offered = false
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "bell.badge.fill").font(.system(size: 34)).foregroundStyle(.white).frame(width: 76, height: 76)
                    .background(Color.brand, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.top, 44).accessibilityHidden(true)
                Text("Know within minutes when your roster changes").font(.largeTitle.weight(.bold)).padding(.top, 22).accessibilityAddTraits(.isHeader)
                Text("Jeppesen does not tell apps when a roster changes. Live watch checks yours every \(liveMinutes) minutes, even when the app is closed, and sends you a notification.")
                    .foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 24)
                Card {
                    point("clock", "Why turn it on", "Without it, iOS decides when the app may check. A change can reach you hours later.")
                    Line()
                    point("location", "Why iOS asks for your location", "This is how iOS lets a closed app stay awake. Your position is never read, saved or sent. Choose “Allow While Using App”.")
                    Line()
                    point("bolt", "What it costs", "More battery. iOS also shows its location sign while it runs.")
                    Line()
                    point("arrow.clockwise", "When it stops", here("If you swipe the app away or restart the iPhone. A notification then asks you to open the app again."))
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .background(Color.base)
        .safeAreaInset(edge: .bottom, spacing: 0) { choices }
        .presentationBackground(Color.base)
        .interactiveDismissDisabled()
        .onChange(of: store.watch.running) { _, on in if on { dismiss() } }
        .sensoryFeedback(trigger: store.watch.running) { _, on in on ? .success : nil }
    }

    private var choices: some View {
        VStack(spacing: 4) {
            if store.watch.denied {
                Text("Location access is off for this app, so Live watch cannot run.").font(.subheadline).foregroundStyle(Color.brandText).multilineTextAlignment(.center).padding(.bottom, 8)
                Button { openSettings() } label: { RedLabel(text: "Open Settings") }.buttonStyle(.plain)
            } else {
                Button(action: turnOn) { RedLabel(text: "Turn on Live watch") }.buttonStyle(.plain).disabled(asking)
            }
            Button("Not now", action: later).font(.headline).foregroundStyle(Color.brandText).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle()).buttonStyle(.plain)
            Text("You can change this in Settings at any time.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background { EdgeFade(edge: .bottom) }
    }

    private func point(_ icon: String, _ title: String, _ words: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(Color.brandText).frame(width: 26).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(words).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Notifications first: without them the watch would find a change and have no way to say so. Then iOS asks for the location.
    private func turnOn() {
        asking = true
        Task {
            _ = await Alerts.ask()
            offered = true
            alerts = true
            liveWatch = true
            asking = false
        }
    }

    /// Alerts still come without Live watch, only later, so iOS is asked for them either way.
    private func later() {
        liveWatch = false
        dismiss()
        Task {
            _ = await Alerts.ask()
            // Only now: the next page must not open under the question of iOS.
            offered = true
        }
    }
}

/// On the main page when Live watch is on but iOS does not let it run: a watch that died in silence is worse than none.
struct WatchCard: View {
    @Environment(RosterStore.self) private var store
    @AppStorage("liveWatch") private var liveWatch = false
    let open: () -> Void

    var body: some View {
        if liveWatch, store.watch.denied {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.slash").font(.subheadline.weight(.semibold)).foregroundStyle(Color.amberText).frame(width: 38, height: 38).background(Color.amberCard, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Live watch is not running").font(.headline)
                        Text("It needs location access to stay awake").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
        }
    }
}

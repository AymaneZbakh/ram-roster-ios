import LocalAuthentication
import SwiftUI
import WebKit

struct SignInPage: View {
    @Environment(RosterStore.self) private var store
    @State private var user = ""
    @State private var password = ""
    @State private var showRam = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var field: Field?
    private enum Field { case user, password }
    private var typing: Bool { field != nil }
    /// An iPad on its side is not high, and its keyboard takes half of it.
    private var tight: Bool { typing && UIDevice.current.userInterfaceIdiom == .pad }

    private var ready: Bool { !user.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty && !store.checking }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // While you type, the page makes room: both boxes and the button stay above the keyboard.
                if !typing { LogoTile(size: 76).padding(.top, 56).transition(.opacity) }
                Text(tight ? "Your roster" : "Your roster,\nalways with you").font(.largeTitle.weight(.bold)).padding(.top, tight ? 12 : 24).padding(.bottom, typing ? 24 : 0).accessibilityAddTraits(.isHeader)
                if !typing { Text("Sign in once with your Royal Air Maroc account. The app then fetches your roster by itself.").foregroundStyle(.secondary).padding(.top, 12).padding(.bottom, 28).transition(.opacity) }
                label("Username")
                TextField("", text: $user).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).focused($field, equals: .user).onSubmit { field = .password }.modifier(Field52()).accessibilityLabel("Username")
                label("Password").padding(.top, 16)
                SecureField("", text: $password).textContentType(.password).submitLabel(.go).focused($field, equals: .password).onSubmit(go).modifier(Field52()).accessibilityLabel("Password")
                if let problem = store.problem {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(problem.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText)
                        Text(problem.advice("")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4).padding(.top, 14)
                    .accessibilityElement(children: .combine)
                }
                Text(here("The same login as the crew portal. It stays locked on this iPhone and is sent only to Royal Air Maroc.")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.vertical, 18)
                Button(action: go) {
                    ZStack {
                        RedLabel(text: store.checking ? "" : "Get my roster")
                        if store.checking { ProgressView().tint(.white) }
                    }
                }
                .buttonStyle(.plain).disabled(!ready).opacity(ready || store.checking ? 1 : 0.45)
                if store.problem == .needsYou {
                    Button("Continue on RAM's page") { showRam = true }.font(.headline).foregroundStyle(Color.brandText).frame(maxWidth: .infinity, minHeight: 54).buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 40)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
            .animation(.snappy, value: typing)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.base)
        .sheet(isPresented: $showRam) { RamPage() }
    }

    private func label(_ text: String) -> some View { Text(text).font(.subheadline).padding(.horizontal, 4).padding(.bottom, 6).accessibilityHidden(true) }

    private func go() {
        guard ready else { return }
        field = nil
        Task {
            await store.signIn(user, password)
            guard store.problem == nil else { password = ""; return }
            // Closes the page when it was opened again for a new password.
            dismiss()
        }
    }
}

private struct Field52: ViewModifier {
    func body(content: Content) -> some View { content.padding(.horizontal, 18).frame(minHeight: 52).background(Color.card, in: Capsule()) }
}

/// RAM's own page, for a step only a person can do. Once the portal opens, the app takes over its session and closes the page.
struct RamPage: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var state = PageState.loading
    @State private var tries = 0

    enum PageState { case loading, shown, failed }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Royal Air Maroc").font(.headline)
                Spacer()
                RoundButton(icon: "xmark", label: "Close") { dismiss() }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            RamWeb(site: .current, state: $state) { cookies in
                dismiss()
                Task { await store.resume(with: cookies) }
            }
            .id(tries)
            .overlay {
                switch state {
                case .shown: EmptyView()
                case .loading: ProgressView("Opening RAM's page").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.base)
                case .failed:
                    VStack(spacing: 16) {
                        Text("RAM's page did not open").font(.headline)
                        Text("Check your connection, then try again.").font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            state = .loading
                            tries += 1
                        } label: { RedLabel(text: "Try again") }.buttonStyle(.plain).frame(maxWidth: 220)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.base)
                }
            }
        }
        .background(Color.base)
    }
}

private struct RamWeb: UIViewRepresentable {
    let site: Site
    @Binding var state: RamPage.PageState
    let done: ([HTTPCookie]) -> Void

    func makeCoordinator() -> Guide { Guide(site: site, tell: { state = $0 }, done: done) }

    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: setup)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: site.roster))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Guide: NSObject, WKNavigationDelegate {
        let site: Site
        let tell: (RamPage.PageState) -> Void
        let done: ([HTTPCookie]) -> Void
        private var finished = false

        init(site: Site, tell: @escaping (RamPage.PageState) -> Void, done: @escaping ([HTTPCookie]) -> Void) { (self.site, self.tell, self.done) = (site, tell, done) }

        func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            // A page that hands over to the next one cancels itself: that is not a failure.
            if (error as? URLError)?.code != .cancelled { tell(.failed) }
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            tell(.shown)
            guard !finished, site.isPortal(view.url) else { return }
            // The page that passes you on to the sign-in also belongs to the portal: it does not count.
            view.evaluateJavaScript("!document.querySelector('input[name=SAMLRequest],input[name=SAMLResponse]')") { [weak self] arrived, _ in
                guard let self, arrived as? Bool == true, !finished else { return }
                finished = true
                view.configuration.websiteDataStore.httpCookieStore.getAllCookies { [done, site] cookies in
                    let host = site.roster.host() ?? ""
                    done(cookies.filter { host == $0.domain || host.hasSuffix($0.domain.hasPrefix(".") ? $0.domain : "." + $0.domain) })
                }
            }
        }
    }
}

/// Hides the roster until Face ID or the phone's code, when asked for in Settings. Like Ma Paie it asks at once,
/// and shows the page as soon as the answer is there.
struct FaceLock: ViewModifier {
    @AppStorage("faceID") private var on = false
    @Environment(\.scenePhase) private var phase
    @State private var open = false
    @State private var asking = false
    /// Not recognised or closed by hand: only now the button is needed.
    @State private var refused = false
    /// Unlocked, while the window of Face ID still closes. iOS calls the app active again only after that.
    @State private var settling = false
    @State private var tries = 0

    private var covered: Bool { on && (!open || phase != .active && !settling) }

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    if covered {
                        VStack(spacing: 24) {
                            LogoTile(size: 76)
                            Button("Unlock") { refused = false; tries = 0; ask() }.font(.headline).foregroundStyle(Color.brandText).frame(minWidth: 120, minHeight: 48)
                                .opacity(refused ? 1 : 0).disabled(!refused).accessibilityHidden(!refused)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.base.ignoresSafeArea())
                        // VoiceOver must not read the page behind it.
                        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
                        // Covers at once, clears softly.
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.25), value: covered)
            }
            .onChange(of: phase, initial: true) { _, new in
                if new == .background { (open, settling, refused, tries) = (false, false, false, 0); return }
                if new == .active { settling = false }
                // Already before the app is fully in front. If that is too early for iOS, it is asked again then.
                if !refused { ask() }
            }
            .onChange(of: on) { open = true }
    }

    private func ask() {
        guard on, !open, !asking else { return }
        asking = true
        tries += 1
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your roster") { passed, error in
            let code = (error as? LAError)?.code
            Task { @MainActor in
                asking = false
                let state = UIApplication.shared.applicationState
                // Without a code on the phone there is nothing to ask for.
                if passed || code == .passcodeNotSet {
                    guard state != .background else { return }
                    settling = state != .active
                    open = true
                } else if code == .notInteractive || code == .systemCancel || code == .appCancel {
                    if state == .active { if tries < 4 { ask() } else { refused = true } }
                } else {
                    refused = true
                }
            }
        }
    }
}

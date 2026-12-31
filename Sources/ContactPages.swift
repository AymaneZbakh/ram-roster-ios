import Contacts
import SwiftUI

/// Saves one person in the iPhone's contacts. An actor for the same reason as AppleCalendar: iOS can be slow to answer.
actor PhoneBook {
    static let shared = PhoneBook()
    private lazy var store = CNContactStore()

    enum Answer { case added, already, denied, failed }

    func add(_ mate: Mate, _ phone: PhoneNumber, _ email: String) async -> Answer {
        guard (try? await store.requestAccess(for: .contacts)) == true else { return .denied }
        let sameNumber = CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: phone.full))
        let known = (try? store.unifiedContacts(matching: sameNumber, keysToFetch: [CNContactFamilyNameKey as CNKeyDescriptor])) ?? []
        guard known.isEmpty else { return .already }
        let new = CNMutableContact()
        new.givenName = mate.first
        new.familyName = mate.last
        new.jobTitle = mate.role
        new.organizationName = "Royal Air Maroc"
        new.phoneNumbers = [CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: phone.full))]
        if !email.isEmpty { new.emailAddresses = [CNLabeledValue(label: CNLabelWork, value: email as NSString)] }
        let request = CNSaveRequest()
        request.add(new, toContainerWithIdentifier: nil)
        do { try store.execute(request) } catch { return .failed }
        return .added
    }
}

// MARK: A colleague

/// Opens from a name in the crew: the ways to reach that person, and your flights together.
struct ColleaguePage: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.openURL) private var openURL
    let mate: Mate
    let times: Times
    @State private var typing = false
    @State private var typed = ""
    @State private var wrong = false
    @State private var copied = ""
    @State private var problem = ""
    @State private var saved: PhoneBook.Answer?
    @FocusState private var focused: Bool

    private var card: ContactCard? { store.crew.card(of: mate) }
    private var own: PhoneNumber? { store.crew.added[mate.id] }

    var body: some View {
        SheetPage(title: "") {
            face
            if typing {
                form
            } else if let phone = card?.phone ?? own {
                ways(phone)
                numbers(phone)
            } else {
                nothing
            }
            together
        }
        // The number keyboard has no key to close it. Any scroll does: pulling down would close the whole page.
        .scrollDismissesKeyboard(.immediately)
        .sensoryFeedback(.success, trigger: saved) { _, new in new == .added }
        .sensoryFeedback(.selection, trigger: copied) { _, new in !new.isEmpty }
    }

    private var face: some View {
        let has = card != nil || own != nil
        let letters = [mate.first, mate.last].compactMap { $0.first }.map { String($0) }.joined()
        return VStack(spacing: 0) {
            Text(letters).font(.title.weight(.semibold)).foregroundStyle(has ? Color.flightText : Color.secondary)
                .frame(width: 76, height: 76).background(has ? Color.flightCard : Color.tile, in: Circle()).accessibilityHidden(true)
            Text(mate.name).font(.title2.weight(.bold)).multilineTextAlignment(.center).padding(.top, 10).accessibilityAddTraits(.isHeader)
            Text(mate.role).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: With a number

    private func ways(_ phone: PhoneNumber) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                way("Call", "phone.fill", phone.call)
                way("Message", "message.fill", phone.message)
                // A number added by hand says nothing about WhatsApp, so WhatsApp itself will tell.
                if card?.whatsApp ?? true { way("WhatsApp", "phone.bubble.left.fill", phone.whatsApp) }
            }
            if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(Color.brandText).padding(.horizontal, 4) }
        }
        .padding(.top, 18)
    }

    private func way(_ name: String, _ icon: String, _ url: URL) -> some View {
        Button {
            problem = ""
            openURL(url) { done in if !done { problem = here("This iPhone cannot do that. Copy the number instead.") } }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.brandText).frame(height: 26).accessibilityHidden(true)
                Text(name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressed())
    }

    private func numbers(_ phone: PhoneNumber) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Card {
                if let card { number("Phone", card.phone) }
                if let own, own != card?.phone {
                    if card != nil { Line() }
                    number(card == nil ? "Phone" : "Added by you", own)
                }
                if let email = card?.email, !email.isEmpty {
                    Line()
                    mail(email)
                }
                if own != nil {
                    Line()
                    Button { startTyping(own) } label: { red("Change the number you added", "pencil") }.buttonStyle(.plain)
                }
                Line()
                Button { Task { saved = await PhoneBook.shared.add(mate, phone, card?.email ?? "") } } label: { red(contactsWords, contactsIcon) }
                    .buttonStyle(.plain).disabled(saved == .added || saved == .already)
            }
            Text(source).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 10)
            if saved == .denied {
                Button("Allow it in Settings") { openSettings() }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandText).buttonStyle(.plain).frame(minHeight: 44).padding(.horizontal, 4)
            }
        }
        .padding(.top, 12)
    }

    private var source: String {
        if saved == .denied { return "Roster may not add to your contacts." }
        return card == nil ? here("Added by you. It stays on this iPhone.") : "Shared by \(mate.first) with this crew, until the day after your last duty together."
    }

    private var contactsWords: String {
        switch saved {
        case .added: "Added to your contacts"
        case .already: "Already in your contacts"
        case .failed: "Not added. Try again"
        case .denied, nil: "Add to my contacts"
        }
    }

    private var contactsIcon: String { saved == .added || saved == .already ? "checkmark" : "person.crop.circle.badge.plus" }

    private func number(_ title: String, _ phone: PhoneNumber) -> some View {
        Button {
            UIPasteboard.general.string = phone.full
            copied = phone.full
        } label: {
            detail(title, phone.shown, copied == phone.full ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.plain).accessibilityHint("Copies the number")
    }

    private func mail(_ email: String) -> some View {
        Button {
            if let url = URL(string: "mailto:" + email) { openURL(url) }
        } label: {
            detail("Email", email, "envelope")
        }
        .buttonStyle(.plain)
    }

    private func detail(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.footnote).foregroundStyle(.secondary)
                Text(value).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            Image(systemName: icon).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .row()
        .accessibilityElement(children: .combine)
    }

    private func red(_ words: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Text(words).fontWeight(.semibold)
            Spacer(minLength: 8)
            Image(systemName: icon).accessibilityHidden(true)
        }
        .foregroundStyle(Color.brandText)
        .row()
    }

    // MARK: Without a number

    private var nothing: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("No number yet").font(.headline)
                Text(CrewService.current == nil ? here("The number of \(mate.name) is not on this iPhone.") : "\(mate.name) is not sharing a number in Roster.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(18).frame(maxWidth: .infinity)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.top, 18)
            Button { startTyping(nil) } label: { RedLabel(text: "Add the number myself") }.buttonStyle(.plain).padding(.top, 14)
            Text(here("Stays on your iPhone. Nobody else sees it.")).font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            if let address = CrewService.invitation {
                ShareLink(item: address, message: Text("Roster shows your RAM roster, and lets the crew of a duty reach each other.")) {
                    Text("Invite to Roster").font(.headline).foregroundStyle(Color.brandText).frame(maxWidth: .infinity, minHeight: 54).background(Color.card, in: Capsule()).contentShape(Capsule())
                }
                .padding(.top, 12)
            }
        }
    }

    // MARK: Typing one in

    private func startTyping(_ old: PhoneNumber?) {
        typed = old?.shown ?? ""
        wrong = false
        withAnimation(.snappy) { typing = true }
        focused = true
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Phone number", text: $typed).keyboardType(.phonePad).focused($focused)
                .padding(.horizontal, 18).frame(minHeight: 52).background(Color.card, in: Capsule())
                .onChange(of: typed) { wrong = false }
            if wrong { Text(PhoneNumber.help).font(.subheadline).foregroundStyle(Color.brandText).padding(.horizontal, 4).padding(.top, 10) }
            Button(action: save) { RedLabel(text: "Save the number") }.buttonStyle(.plain).padding(.top, 14)
            HStack {
                Button("Cancel") { stopTyping() }.foregroundStyle(Color.brandText).frame(minHeight: 48)
                Spacer()
                if own != nil {
                    Button("Remove the number") {
                        store.crew.add(nil, for: mate)
                        stopTyping()
                    }
                    .foregroundStyle(Color.brandText).frame(minHeight: 48)
                }
            }
            .font(.subheadline.weight(.semibold)).buttonStyle(.plain).padding(.horizontal, 8)
        }
        .padding(.top, 18)
    }

    private func save() {
        guard let phone = PhoneNumber(typed) else { wrong = true; return }
        store.crew.add(phone, for: mate)
        saved = nil
        stopTyping()
    }

    private func stopTyping() {
        focused = false
        withAnimation(.snappy) { typing = false }
    }

    // MARK: Together

    @ViewBuilder private var together: some View {
        let id = Colleague(mate: mate).id
        if let one = Colleague.all(store.allFlights, me: store.roster?.crewId ?? "", now: Now.date).first(where: { $0.id == id }) {
            Heading(title: "Together")
            Card {
                fact("Next flight", one.next.map { "\(Times.short(times.day($0.start))), \($0.to)" } ?? "Not planned", strong: one.next != nil)
                Line()
                fact("So far", one.flown == 1 ? "1 flight" : "\(one.flown) flights", strong: false)
            }
        }
    }

    private func fact(_ name: String, _ value: String, strong: Bool) -> some View {
        HStack {
            Text(name)
            Spacer(minLength: 8)
            Text(value).fontWeight(strong ? .semibold : .regular).foregroundStyle(strong ? Color.primary : Color.secondary)
        }
        .row()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Your own card

/// Your number for the crew of your duties. Offered once after signing in, then in Settings.
struct ContactCardPage: View {
    @Environment(RosterStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardOffered") private var offered = false
    @State private var phone = ""
    @State private var shares = true
    @State private var whatsApp = true
    @State private var wrong = false
    @State private var asksToDelete = false
    @State private var saves = 0
    @FocusState private var focused: Bool

    /// The name in RAM's own crew lists.
    private var name: String {
        guard let roster = store.roster else { return "" }
        let crews = roster.duties.lazy.flatMap { duty in duty.flights.flatMap(\.crew) + duty.crew }
        return crews.first { $0.id == roster.crewId && !$0.name.isEmpty }?.name ?? "Crew number \(roster.crewId)"
    }

    /// The roster holds no email. Many sign in to RAM with theirs.
    private var email: String {
        let user = store.login?.user ?? ""
        return ContactCard.isEmail(user) ? user : ""
    }

    var body: some View {
        SheetPage(title: "Your contact card") {
            Text("So the crew on your duties can reach you.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.bottom, 14)
            Card {
                locked("Name", name)
                Line()
                typedPhone
                if !email.isEmpty {
                    Line()
                    locked("Email", email)
                }
            }
            if wrong { Text(PhoneNumber.help).font(.subheadline).foregroundStyle(Color.brandText).padding(.horizontal, 4).padding(.top, 10) }
            Heading(title: "Sharing")
            Card {
                Setting(title: "Share with my crew", note: "Only people on the same duty as you") { Toggle("Share with my crew", isOn: $shares).labelsHidden().tint(Color.brand) }
                Line()
                Setting(title: "I use WhatsApp", note: "Adds a WhatsApp button") { Toggle("I use WhatsApp", isOn: $whatsApp).labelsHidden().tint(Color.brand) }
            }
            Button(action: save) { RedLabel(text: "Save my card") }.buttonStyle(.plain).padding(.top, 18)
            last
            Text("Change your number or delete your card at any time in Settings.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 4)
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: fill)
        // Swiped away counts as "Not now".
        .onDisappear { offered = true }
        .sensoryFeedback(.success, trigger: saves)
    }

    @ViewBuilder private var last: some View {
        if store.crew.mine == nil {
            Button { dismiss() } label: { quiet("Not now") }.buttonStyle(.plain)
        } else {
            Button { asksToDelete = true } label: { quiet("Delete my card") }.buttonStyle(.plain)
                .confirmationDialog("Delete your card?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    Button("Delete my card", role: .destructive, action: delete)
                } message: {
                    Text("Your crew stops seeing your number at their next refresh. A number they saved in their own contacts stays there. If you filled in a card on another device, delete it there too.")
                }
        }
    }

    private func quiet(_ words: String) -> some View {
        Text(words).font(.headline).foregroundStyle(Color.brandText).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
    }

    private func locked(_ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 66, alignment: .leading)
            Text(value).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Image(systemName: "lock.fill").font(.footnote).accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary.opacity(0.6))
        .row()
        .background(Color.tile)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Comes from your RAM login and cannot be changed")
    }

    private var typedPhone: some View {
        HStack(spacing: 10) {
            Text("Phone").foregroundStyle(.secondary).frame(width: 66, alignment: .leading).accessibilityHidden(true)
            TextField("06 00 00 00 00", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber).focused($focused).accessibilityLabel("Phone")
        }
        .row()
        .onTapGesture { focused = true }
        .onChange(of: phone) { wrong = false }
        .onChange(of: focused) { _, on in
            // Shows the country it will be saved with.
            if !on, let number = PhoneNumber(phone) { phone = number.shown }
        }
    }

    private func fill() {
        guard let mine = store.crew.mine else { return }
        phone = mine.card.phone.shown
        shares = mine.shares
        whatsApp = mine.card.whatsApp
    }

    private func save() {
        guard let number = PhoneNumber(phone), let crew = store.roster?.crewId else { wrong = true; return }
        store.crew.keep(ContactCard(crew: crew, phone: number, email: email, whatsApp: whatsApp, made: Int(Now.date.timeIntervalSince1970)), shares: shares)
        saves += 1
        pass()
    }

    private func delete() {
        store.crew.removeMine()
        pass()
    }

    private func pass() {
        let (crew, roster) = (store.crew, store.roster)
        Task { await crew.sync(roster, byHand: true) }
        dismiss()
    }
}

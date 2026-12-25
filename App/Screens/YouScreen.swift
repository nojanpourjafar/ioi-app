import IOICore
import IOIPrivate
import IOIWire
import SwiftUI

struct YouScreen: View {
    @Environment(AppModel.self) var model
    @State var page: LegalPage?
    @State var deleting = false
    @State var error: String?
    let open: (Route) -> Void

    var body: some View {
        NavigationStack {
            Page {
                Heading("You")
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Text("\(model.braveWeeks)").figure(.head)
                    Muted(model.braveWeeks == 1 ? "brave week" : "brave weeks")
                }
                .accessibilityElement(children: .combine)
                Muted("A week with an approach. One empty week is fine, two in a row start over.", font: .footnote)
                link("Your entries", counted(model.entries.count, "entry", "entries")) { EntriesScreen(open: open) }
                Heading("Only on your devices", font: .title).padding(.top, 12)
                VStack(spacing: 0) {
                    link("Saved contacts", "\(model.entries.filter { model.contact($0.id) != nil }.count) on this iPhone") {
                        ContactsScreen()
                    }
                    link("Selfies", "Only you, in your own recap") { SelfiesScreen() }
                }
                Heading("Friends can see", font: .title).padding(.top, 12)
                VStack(spacing: 0) {
                    Line { TwoLines(title: "Scores", detail: "Always, to accepted friends") }
                    Line { TwoLines(title: "Posted recaps", detail: "Only the days you post") }
                }
                VStack(spacing: 0) {
                    link("Blocked people", "\(model.blocked.count)") { BlockedScreen() }
                    button("Privacy policy", "What we store and why") { page = .privacy }
                    button("Community rules") { page = .rules }
                    button("Contact", "How to reach us") { page = .contact }
                    button("Acknowledgements") { page = .licences }
                    button("Sign out") {
                        Task {
                            do { try await model.signOut() } catch { self.error = "Couldn't sign out. Try again." }
                        }
                    }
                    button("Delete account", colour: .danger) { deleting = true }
                }
                .padding(.top, 12)
                ErrorText(text: error)
            } footer: {
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(item: $page) { LegalScreen(page: $0) }
        .fullScreenCover(isPresented: $deleting) { DeleteAccountScreen() }
    }

    private func link(_ title: String, _ detail: String,
                      @ViewBuilder to destination: @escaping () -> some View) -> some View {
        NavigationLink {
            destination()
        } label: {
            row(title, detail, .ink)
        }
        .buttonStyle(.plain)
    }

    private func button(_ title: String, _ detail: String = "", colour: Color = .ink,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { row(title, detail, colour) }.buttonStyle(.plain)
    }

    private func row(_ title: String, _ detail: String, _ colour: Color) -> some View {
        Line {
            TwoLines(title: title, detail: detail).foregroundStyle(colour)
            Text("›").foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }
}

private struct EntriesScreen: View {
    @Environment(AppModel.self) private var model
    let open: (Route) -> Void

    var body: some View {
        Page {
            Heading("Your entries")
            if model.entries.isEmpty { Muted("Nothing yet. Noticing counts when it happens.") }
            VStack(spacing: 0) {
                ForEach(model.entries, id: \.id.raw) { entry in
                    Button { open(.detail(entry.id)) } label: {
                        Line {
                            DayMarkShape(approached: entry.approached == .yes, late: isLate(entry))
                            TwoLines(title: "\(entry.approached == .yes ? "Approached" : "IOI"), \(entry.mark.clock)",
                                     detail: dayName(model.day(of: entry), today: model.today))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } footer: {
        }
    }
}

private struct ContactsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var shown: Set<IOIID> = []
    @State private var deleting = false

    var body: some View {
        let saved = model.entries.compactMap { entry in model.contact(entry.id).map { (entry: entry, contact: $0) } }
        Page {
            Heading("Saved contacts")
            Muted("Only on this iPhone. Never uploaded or backed up.", font: .footnote)
            if saved.isEmpty { Muted("None saved.") }
            VStack(spacing: 0) {
                ForEach(saved, id: \.entry.id.raw) { item in
                    Line {
                        let kind = item.contact.kind == .instagram ? "Instagram" : "Number"
                        TwoLines(title: shown.contains(item.entry.id)
                                    ? item.contact.value : "\(kind), saved \(item.entry.mark.clock)",
                                 detail: dayName(model.day(of: item.entry), today: model.today))
                        Button(shown.contains(item.entry.id) ? "Hide" : "Show") {
                            shown.formSymmetricDifference([item.entry.id])
                        }
                        .buttonStyle(.app(.secondary, compact: true))
                        .accessibilityLabel(
                            "\(shown.contains(item.entry.id) ? "Hide" : "Show") contact saved \(item.entry.mark.clock)")
                    }
                }
            }
        } footer: {
            if !saved.isEmpty {
                Button("Delete all contacts") { deleting = true }.buttonStyle(.app(.secondary))
            }
        }
        .confirmationDialog("Delete all saved contacts?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) {
                for item in saved { model.setContact(item.entry.id, item.contact.kind, "") }
            }
            Button("Keep them", role: .cancel) {}
        }
    }
}

private struct SelfiesScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let taken = model.entries.filter { $0.selfieFile != nil }
        Page {
            Heading("Selfies")
            Muted("Only on this iPhone, only in your own recap. Delete an entry to delete its selfie.", font: .footnote)
            if taken.isEmpty { Muted("None yet.") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(taken, id: \.id.raw) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        SelfieImage(url: model.selfieURL(entry), width: 96)
                        Muted("\(dayName(model.day(of: entry), today: model.today)) \(entry.mark.clock)", font: .footnote)
                    }
                }
            }
        } footer: {
        }
    }
}

private struct BlockedScreen: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?

    var body: some View {
        Page {
            Heading("Blocked people")
            if model.blocked.isEmpty { Muted("Nobody is blocked.") }
            ErrorText(text: error)
            VStack(spacing: 0) {
                ForEach(model.blocked, id: \.id.raw) { person in
                    Line {
                        Text(person.name).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Unblock") {
                            Task {
                                do { try await model.unblock(person.id) } catch {
                                    self.error = "That didn't go through. Try again."
                                }
                            }
                        }
                        .buttonStyle(.app(.secondary, compact: true))
                        .accessibilityLabel("Unblock \(person.name)")
                    }
                }
            }
            Muted("Unblocking doesn't make you friends again.", font: .footnote)
        } footer: {
        }
        .task { await model.refreshSocial() }
    }
}

private struct DeleteAccountScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Page(centred: true) {
            Heading("Delete your account?")
            Muted("Your entries, friends and scores are removed from our servers. Safety reports are kept for 12 months. Contacts and selfies on this iPhone are erased too. This can't be undone.")
            ErrorText(text: error)
        } footer: {
            Button("Delete everything") {
                busy = true
                Task {
                    do { try await model.deleteAccount() } catch {
                        self.error = "Couldn't delete it yet. Check your connection and try again."
                        busy = false
                    }
                }
            }
            .buttonStyle(.app(.destructive))
            Button("Keep my account") { dismiss() }.buttonStyle(.app(.secondary))
        }
        .disabled(busy)
    }
}

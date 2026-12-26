import Accessibility
import IOICore
import IOIPrivate
import IOIWire
import SwiftUI
import UIKit

struct YouScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    @Environment(\.scenePhase) var scenePhase
    @State var page: LegalPage?
    @State var deleting = false
    @State var signingOut = false
    @State var signingOutOthers = false
    @State var done: String?
    @State var error: String?
    @State var noteRefused = false
    let open: (Route) -> Void

    var body: some View {
        NavigationStack {
            Page {
                Heading("You")
                if case .ready(let me) = model.account { Heading(me.name, font: .title) }
                VStack(alignment: .leading, spacing: 0) {
                    link("Your entries", model.entries.isEmpty ? (model.checkingEarlier ? "" : "None yet") : "\(model.entries.count) logged") { EntriesScreen(open: open) }
                    Line {
                        Toggle(isOn: Binding(get: { model.eveningNote }, set: { on in
                            noteRefused = false
                            Task {
                                let done = await model.setEveningNote(on)
                                noteRefused = on && !done
                            }
                        })) {
                            TwoLines(title: "Evening recap", detail: "One quiet note at 20:30, only on days you logged")
                        }
                        // White knob on grey read as off. The knob cannot be coloured, so the track carries it.
                        .tint(Color.flare)
                        .accessibilityIdentifier("eveningRecap")
                    }
                    ErrorText(text: noteRefused ? "Notifications are off in Settings." : nil)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Heading("Only on your devices", font: .title)
                    link("Saved contacts", contactsDetail) {
                        ContactsScreen()
                    }
                    link("Selfies", "Only on this iPhone") { SelfiesScreen() }
                    if let average = model.awkwardnessAverages {
                        Line {
                            TwoLines(title: "Expected \(tenths(average.expected)), was \(tenths(average.was))",
                                     detail: "Average awkwardness out of 5, over \(average.count) approaches you guessed first")
                        }
                    }
                }
                .padding(.top, 24)
                VStack(alignment: .leading, spacing: 0) {
                    Heading("Friends can see", font: .title)
                    Line { TwoLines(title: "Name, score and counts", detail: "By day, even if you don't post") }
                    Line { TwoLines(title: "Posted recaps", detail: "Times, only for days you post") }
                }
                .padding(.top, 24)
                VStack(spacing: 0) {
                    // The list isn't saved, so offline it is unknown rather than empty.
                    link("Blocked people", !model.blocked.isEmpty ? "\(model.blocked.count)"
                         : model.sync.offline ? "" : "Nobody") { BlockedScreen() }
                    button("Privacy policy", "What we store and why") { page = .privacy }
                    button("Terms") { page = .terms }
                    button("Community rules") { page = .rules }
                    button("Contact", "How to reach us") { page = .contact }
                    button("Acknowledgements") { page = .licences }
                    button("Sign out other devices", arrow: false) { signingOutOthers = true }
                        .confirmationDialog("Sign out other devices?", isPresented: $signingOutOthers,
                                            titleVisibility: .visible) {
                            Button("Sign them out") { signOutOthers() }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This iPhone stays signed in.")
                        }
                    button("Sign out", arrow: false) { signingOut = true }
                        .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
                            Button("Yes, sign out") {
                                error = nil
                                Task {
                                    do { try await model.signOut() } catch {
                                        self.error = "Couldn't sign out. Try again."
                                    }
                                }
                            }
                            Button("Stay signed in", role: .cancel) {}
                        } message: {
                            Text(signOutMessage)
                        }
                    button("Delete account", colour: .danger) { deleting = true }
                }
                // Further off, or it reads as more that friends can see.
                .padding(.top, 48)
                if let done { Muted(done, font: .footnote) }
                ErrorText(text: error)
            } footer: {
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        // Notifications can be turned off or on in Settings while the app is away. After the first
        // answer iOS only reports, with no prompt.
        .task(id: scenePhase) {
            guard scenePhase == .active, model.eveningNote || noteRefused else { return }
            noteRefused = !(await model.requestNotifications())
        }
        .sheet(item: $page) { LegalScreen(page: $0) }
        .fullScreenCover(isPresented: $deleting) { DeleteAccountScreen() }
    }

    private func signOutOthers() {
        error = nil
        done = nil
        Task {
            do {
                try await model.signOutOthers()
                let said = "Other devices are signed out. One already open can last up to an hour."
                done = said
                announceResult(said)
            } catch {
                self.error = "Couldn't sign out other devices. Check your connection and try again."
            }
        }
    }

    private var signOutMessage: String {
        let waiting = model.sync.waiting.count
        let kept = "Your entries stay on this iPhone. Sign in with the same email to see them again."
        return waiting == 0 ? kept
            : "\(counted(waiting, "change")) not uploaded yet. Sign in again to finish uploading. " + kept
    }

    private func tenths(_ value: Int) -> String { "\(value / 10).\(value % 10)" }

    private var contactsDetail: String {
        // A loop: a closure here would check the actor on every entry ever logged.
        var count = 0
        for entry in model.entries where model.contact(entry.id) != nil { count += 1 }
        return count == 0 ? "None on this iPhone" : "\(count) on this iPhone"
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

    private func button(_ title: String, _ detail: String = "", colour: Color = .ink, arrow: Bool = true,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { row(title, detail, colour, arrow: arrow) }.buttonStyle(.plain)
    }

    private func row(_ title: String, _ detail: String, _ colour: Color, arrow: Bool = true) -> some View {
        Line {
            TwoLines(title: title, detail: detail).foregroundStyle(colour)
            // Stacked rows have no right edge for it.
            if arrow, !textSize.isAccessibilitySize { Text("›").foregroundStyle(Color.muted).accessibilityHidden(true) }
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
            if model.entries.isEmpty { Muted(nothingYet(model)).padding(.top, 12) }
            // Lazy: a year of logging is thousands of rows.
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.entries, id: \.id.raw) { entry in
                    Button { open(.detail(entry.id)) } label: {
                        Line {
                            HStack(spacing: 12) {
                                DayMarkShape(approached: entry.approached == .yes, late: isLate(entry))
                                VStack(alignment: .leading, spacing: 4) {
                                    TimeAndWord(entry: entry)
                                    Muted(dayName(model.day(of: entry), today: model.today)
                                          + (isLate(entry) ? " · added late" : ""), font: .footnote)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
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
            if saved.isEmpty { Muted("None saved.").padding(.top, 12) }
            LazyVStack(spacing: 0) {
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
                            "\(shown.contains(item.entry.id) ? "Hide" : "Show") contact saved \(item.entry.mark.clock), "
                                + dayName(model.day(of: item.entry), today: model.today))
                    }
                }
            }
        } footer: {
            if !saved.isEmpty {
                Button("Delete all contacts") { deleting = true }.buttonStyle(.app(.secondary))
                    .confirmationDialog("Delete all saved contacts?", isPresented: $deleting,
                                        titleVisibility: .visible) {
                        Button("Delete all", role: .destructive) {
                            model.deleteAllContacts()
                            // Spoken only if they are really gone: the list just empties.
                            if !model.entries.contains(where: { model.contact($0.id) != nil }) {
                                announceResult("Contacts deleted")
                            }
                        }
                        Button("Keep them", role: .cancel) {}
                    }
            }
        }
    }
}

private struct SelfiesScreen: View {
    @Environment(AppModel.self) private var model
    /// The column widens with the date under each picture.
    @ScaledMetric(relativeTo: .footnote) private var column: CGFloat = 96

    var body: some View {
        let taken = model.entries.filter { $0.selfieFile != nil }
        Page {
            Heading("Selfies")
            Muted("Only on this iPhone. To remove one, open its entry.", font: .footnote)
            if taken.isEmpty { Muted("None yet.").padding(.top, 12) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(taken, id: \.id.raw) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        let when = "\(dayName(model.day(of: entry), today: model.today)) \(entry.mark.clock)"
                        // Spoken with its picture, so the pictures can be told apart.
                        SelfieThumbnail(url: model.selfieURL(entry)).accessibilityValue(when)
                        Muted(when, font: .footnote).accessibilityHidden(true)
                    }
                }
            }
        } footer: {
        }
    }
}

/// Decodes a small copy off the main thread; a year of full-size selfies would stall the grid.
private struct SelfieThumbnail: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.surface
            }
        }
        .frame(width: 96, height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement()
        .accessibilityLabel("Your selfie")
        .accessibilityAddTraits(.isImage)
        .task(id: url) {
            guard let url, let full = UIImage(contentsOfFile: url.path), full.size.width > 0 else { return }
            // Three pixels per point, keeping the shape.
            let width: CGFloat = 288
            let size = CGSize(width: width, height: width * full.size.height / full.size.width)
            image = await full.byPreparingThumbnail(ofSize: size)
        }
        // Hundreds of pictures scrolled past would otherwise all stay in memory.
        .onDisappear { image = nil }
    }
}

private struct BlockedScreen: View {
    @Environment(AppModel.self) private var model
    @State private var error: String?
    @State private var loaded = false
    /// A second tap would be refused and look like a failure.
    @State private var busy: Set<UserID> = []

    var body: some View {
        Page {
            Heading("Blocked people")
            if model.blocked.isEmpty {
                if !loaded {
                    ProgressView().tint(.ink).frame(maxWidth: .infinity).padding(.top, 32)
                        .accessibilityLabel("Loading blocked people")
                } else {
                    Muted(model.sync.offline ? "Couldn't load the list. Check your connection." : "Nobody is blocked.")
                        .padding(.top, 12)
                    if model.sync.offline {
                        Button("Try again") {
                            loaded = false
                            Task { await load() }
                        }
                        .buttonStyle(.app(.secondary))
                    }
                }
            }
            ErrorText(text: error)
            VStack(spacing: 0) {
                ForEach(model.blocked, id: \.id.raw) { person in
                    Line {
                        Text(person.name).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Unblock") {
                            guard busy.insert(person.id).inserted else { return }
                            error = nil
                            Task {
                                do {
                                    try await model.unblock(person.id)
                                    announceResult("Unblocked \(person.name)")
                                } catch {
                                    self.error = "That didn't go through. Try again."
                                }
                                busy.remove(person.id)
                            }
                        }
                        .buttonStyle(.app(.secondary, compact: true))
                        .disabled(busy.contains(person.id))
                        .accessibilityLabel("Unblock \(person.name)")
                    }
                }
            }
            if !model.blocked.isEmpty { Muted("Unblocking doesn't make you friends again.", font: .footnote) }
        } footer: {
        }
        .motion(model.blocked.map(\.id.raw))
        .task { await load() }
    }

    private func load() async {
        await model.refreshSocial()
        loaded = true
    }
}

struct DeleteAccountScreen: View {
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
            Button(busy ? "Deleting…" : "Delete everything") {
                busy = true
                error = nil
                Task {
                    do {
                        try await model.deleteAccount()
                        // Opened from "Not yet.", which stays on screen: without this the cover never leaves.
                        dismiss()
                    } catch {
                        self.error = "Couldn't delete it yet. Check your connection and try again."
                        busy = false
                    }
                }
            }
            .buttonStyle(.app(.destructive))
            Button("Keep my account") {
                model.dismissDeletionNote()
                dismiss()
            }
            .buttonStyle(.app(.secondary))
        }
        .disabled(busy)
    }
}

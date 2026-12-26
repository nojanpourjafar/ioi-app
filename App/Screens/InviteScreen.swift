import Accessibility
import IOIBackend
import IOIWire
import SwiftUI

/// The invite web page; project.yml leaves it empty until the site has an address.
private let invitePage = Bundle.main.object(forInfoDictionaryKey: "InvitePage") as? String ?? ""

struct InviteScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    /// Set when opened from an invite link.
    var received: String?
    @State var code: String?
    @State var entering = false
    @State var text = ""
    @State var error: String?
    @State var sent = false
    @State var busy = false
    /// No code was made for a reason another try can fix.
    @State var retry = false
    @FocusState var typing: Bool

    var body: some View {
        // A step forward, so it comes in from the right like the others.
        ZStack {
            Group {
                if entering || received != nil {
                    enter
                } else {
                    mine
                }
            }
            .transition(.push(from: .trailing))
        }
        .motion(entering)
        .onChange(of: entering) { AccessibilityNotification.ScreenChanged().post() }
    }

    private var mine: some View {
        Page {
            Heading("Invite a friend")
            Muted("For friends in your age group: 14 to 17, or 18 and over.")
            if let code {
                VStack(alignment: .leading, spacing: 12) {
                    Text(code)
                        .font(.number)
                        .tracking(2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .accessibilityLabel("Your invite code: \(code.map(String.init).joined(separator: " "))")
                        .accessibilityIdentifier("inviteCode")
                    Muted("Works once, for 7 days. Their request shows up in Friends.", font: .footnote)
                }
                // Little enough that Close is whole on a small phone.
                .padding(.top, 8)
                // It takes a moment, and takes the spinner or Try again with it.
                .onAppear { announceResult("Your code is ready") }
            } else if error == nil {
                ProgressView().tint(.ink).frame(maxWidth: .infinity).padding(.top, 32)
                    .accessibilityLabel("Making your code")
            }
            ErrorText(text: error)
            if retry {
                Button("Try again") { Task { await makeCode() } }.buttonStyle(.app(.secondary))
            }
        } footer: {
            if let code {
                ShareLink(item: inviteMessage(code: code, app: appName, page: invitePage)) {
                    // Without an invite page the message carries no link worth tapping.
                    Text(invitePage.isEmpty ? "Share invite code" : "Share invite link")
                }
                .buttonStyle(.app())
            }
            Button("Enter a friend's code") { entering = true }.buttonStyle(.app(.secondary))
            Button("Close") { dismiss() }.buttonStyle(.app(.quiet))
        }
        .task { if code == nil { await makeCode() } }
    }

    private func makeCode() async {
        retry = false
        error = nil
        do { code = try await model.createInvite() } catch BackendError.rejected {
            // The server allows 20 unused codes, and every visit to this screen makes one.
            error = "You have too many unused codes. Send one you already shared, or try again in a few days."
        } catch {
            self.error = "Couldn't make a code. Check your connection and try again."
            retry = true
        }
    }

    private var enter: some View {
        Page {
            Heading(received?.isEmpty == false ? "Add your friend?" : "Enter their code")
            Muted("Only add someone you know in real life. If they accept, they see your name and counts.")
            // A link can open this while friends are off: "can't be used" would blame the code.
            if model.isAgeDisputed { FriendsOffNotice() }
            TextField("Code", text: $text)
                .font(.head)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(redeem)
                .field(failed: error != nil)
                // The complaint was about the old text.
                .onChange(of: text) { error = nil }
                .disabled(sent)
                .accessibilityLabel("Friend's invite code")
                .accessibilityIdentifier("codeField")
                // Voice Control needs the word in the empty field.
                .accessibilityInputLabels(["Code", "Friend's invite code"] as [String])
                .onTapGesture { typing = true }
                .padding(.top, 12)
            ErrorText(text: error)
            // The same for every refusal, so it says nothing about the other person.
            if error == refused {
                Muted("A code works once, for 7 days, and only within one age group. Check it or ask for a new one. After several wrong tries, wait an hour.", font: .footnote)
            }
            if received == "" && text.isEmpty { Muted("That link is incomplete. Type the code from the message.") }
            if sent { Muted("Request sent. If you aren't friends yet, you will be once they accept.") }
        } footer: {
            if !sent {
                Button(busy ? "Sending…" : "Add friend", action: redeem)
                    .buttonStyle(.app())
                    .disabled(text.isEmpty || busy || model.isAgeDisputed)
            }
            Button(sent ? "Done" : "Cancel") { dismiss() }.buttonStyle(.app(sent ? .primary : .quiet))
        }
        .onAppear {
            if let received, text.isEmpty { text = received }
            // Nothing to check in an empty field, so the keyboard comes up ready.
            if text.isEmpty { typing = true }
        }
    }

    private var refused: String { "This invite can't be used." }

    private func redeem() {
        guard !text.isEmpty && !busy && !sent && !model.isAgeDisputed else { return }
        // A whole pasted message is fine. Anything else is caught here, before it counts as a wrong try.
        guard let code = inviteCode(text) else {
            let message = "A code is 10 letters and numbers. Check it and try again."
            sayAgain(message, if: error)
            error = message
            return
        }
        busy = true
        error = nil
        Task {
            do {
                try await model.redeemInvite(code: code)
                sent = true
                error = nil
                typing = false
                announceResult("Request sent. If you aren't friends yet, you will be once they accept.")
            } catch BackendError.rejected {
                error = refused
            } catch {
                self.error = "Couldn't connect. Check your connection and try again."
            }
            busy = false
        }
    }
}

struct RequestsScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    @Environment(\.dismiss) var dismiss
    @State var person: Person?
    @State var error: String?
    /// Requests whose answer is on its way: a second tap would be refused and look like a failure.
    @State var busy: Set<UserID> = []

    var body: some View {
        Page {
            Heading("Friend requests")
            Muted("Friends see your name, counts and posted recaps. Never contacts or selfies. Accept only if they told you they sent it.")
            ErrorText(text: error)
            if model.requests.isEmpty { Muted("No requests left.").padding(.top, 12) }
            ForEach(model.requests, id: \.id.raw) { request in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(request.name).font(.body.bold())
                        Spacer()
                        MoreButton(name: request.name) { person = Person(user: request, isFriend: false) }
                    }
                    let layout = textSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        Button("Accept") { answer(request.id, true) }.buttonStyle(.app())
                        Button("Decline") { answer(request.id, false) }.buttonStyle(.app(.secondary))
                    }
                    .disabled(busy.contains(request.id))
                    Rectangle().fill(Color.divider).frame(height: 1)
                }
                // So Accept and Decline are heard as belonging to this person.
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(request.name)'s request")
            }
        } footer: {
            Button("Close") { dismiss() }.buttonStyle(.app(.quiet))
        }
        // The rows below an answered one close up rather than jump.
        .motion(model.requests.map(\.id.raw))
        .sheet(item: $person) { SafetySheet(person: $0) }
    }

    private func answer(_ user: UserID, _ accept: Bool) {
        guard busy.insert(user).inserted else { return }
        error = nil
        Task {
            do {
                try await model.answerRequest(from: user, accept: accept)
                // Spoken, or the row just vanishes.
                announceResult(accept ? "Accepted" : "Declined")
            } catch BackendError.rejected {
                error = "That request can't be answered any more."
                await model.refreshSocial()
            } catch {
                self.error = "That didn't go through. Try again."
            }
            busy.remove(user)
        }
    }
}

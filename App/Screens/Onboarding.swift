import Accessibility
import IOIBackend
import IOICore
import IOIWire
import SwiftUI
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// Where the address waiting for a code is kept, for as long as the scene is.
let codeSentToKey = "codeSentTo"

/// Signed out, or signed in without a profile.
struct Onboarding: View {
    @Environment(AppModel.self) var model
    enum Step { case intro, birth, consent, email, code, name }
    @State var step = Step.intro
    /// `yyyy-MM-dd`, empty until the birth date screen is passed.
    @State var birthDate = ""
    @State var email = ""
    @State var agreed = false
    /// Kept here, so going back to fix the birth date doesn't lose it.
    @State var name = ""
    /// False after "I have an account", which must not create one.
    @State var creating = true
    @State var page: LegalPage?
    @State var deleting = false
    /// iOS may end the app while the person is in Mail for the code: these bring the code screen back.
    @SceneStorage(codeSentToKey) var codeSentTo = ""
    @SceneStorage("codeCreates") var codeCreates = true

    var body: some View {
        // One calm cross-fade between steps, forward or back.
        ZStack {
            Group {
                if model.isUnderAge || model.isAgeHeld {
                    notYet
                } else {
                    switch step {
                    case .intro: intro
                    case .birth: BirthDateStep(given: birthDate, back: { step = .intro }, leave: useAnotherEmail) { birthDate = $0; step = .consent }
                    case .consent: ConsentStep(agreed: $agreed, open: { page = $0 }, back: { step = .birth }) {
                        // Someone who already verified their email only lacks a profile. Offline, that
                        // isn't known yet, and they must not be sent for a second code.
                        // Reached by Back from a restored code screen, there is no birth date yet.
                        step = model.account == .signedOut ? .email : birthDate.isEmpty ? .birth : .name
                    }
                    case .email: EmailStep(email: $email, creating: creating,
                                           back: { step = creating ? .consent : .intro },
                                           contact: { page = .contact }) { step = .code }
                    case .code: CodeStep(email: email, creating: creating, changeEmail: { step = .email },
                                         setUp: setUp, contact: { page = .contact }) {
                        // "I have an account" skipped the age and consent screens, or Back left them unanswered.
                        step = birthDate.isEmpty || !agreed ? .birth : .name
                    }
                    case .name: NameStep(birthDate: birthDate, name: $name, back: { step = .birth }, contact: { page = .contact })
                    }
                }
            }
            .transition(.opacity)
        }
        .background(Color.base.ignoresSafeArea())
        .motion(step, .easeOut(duration: 0.25))
        .motion(model.isUnderAge, .easeOut(duration: 0.25))
        .onChange(of: step) {
            codeSentTo = step == .code ? email : ""
            codeCreates = creating
            AccessibilityNotification.ScreenChanged().post()
        }
        .onAppear {
            // Not in UI tests, where one launch must not start where the last one stopped.
            guard !isDemoRun, step == .intro, model.account == .signedOut, !codeSentTo.isEmpty else { return }
            email = codeSentTo
            creating = codeCreates
            // The birth date isn't kept, so a new account is asked it again after the code.
            step = .code
        }
        // "Not yet." takes over without a change of step.
        .onChange(of: model.isUnderAge || model.isAgeHeld) { AccessibilityNotification.ScreenChanged().post() }
        // A session that ends before the name is saved would fail there for good.
        .onChange(of: model.account == .signedOut) { _, out in
            if out && step == .name { step = .intro }
        }
        .sheet(item: $page) { LegalScreen(page: $0) }
        .fullScreenCover(isPresented: $deleting) { DeleteAccountScreen() }
    }

    private var intro: some View {
        Page(centred: true) {
            if model.deletionUnconfirmed { deletionNote }
            VStack(alignment: .leading, spacing: -12) {
                Text("Your day,").font(.number)
                Text("played back.").font(.numberQuiet)
            }
            // A wrapped title pushes both buttons off a small phone at large text.
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Muted("An IOI is a look or a smile you noticed. Log it, say hello only if it feels right, then replay your day tonight. Not a dating app.")
                .padding(.vertical, 12)
            if model.pendingInvite != nil {
                Muted("You opened an invite. Set up or sign in first, then decide about adding them.")
                    .padding(.bottom, 12)
            }
            ExampleDay()
        } footer: {
            if model.account == .signedOut {
                Button("Set up \(appName)", action: setUp).buttonStyle(.app())
                Button("I have an account") {
                    creating = false
                    step = .email
                }
                .buttonStyle(.app(.quiet))
            } else {
                // Signed in with no profile yet: no second code, and the account can still be removed.
                Button("Finish setting up", action: setUp).buttonStyle(.app())
                Button("Use another email", action: useAnotherEmail).buttonStyle(.app(.quiet))
                Button("Delete account") { deleting = true }.buttonStyle(.app(.quiet))
            }
        }
    }

    private var deletionNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Notice(title: "Your account may still be on our server",
                   detail: "This iPhone's copy was erased before our server confirmed. To finish deleting, sign in once more and delete it again, or write to us.")
            HStack(spacing: 16) {
                Button("Contact") { page = .contact }.buttonStyle(.app(.quiet, compact: true))
                Button("Dismiss") { model.dismissDeletionNote() }.buttonStyle(.app(.quiet, compact: true))
            }
        }
        .padding(.bottom, 12)
    }

    private func setUp() {
        creating = true
        step = .birth
    }

    private func useAnotherEmail() {
        Task {
            try? await model.signOut()
            email = ""
            // Someone else may be next.
            birthDate = ""
            agreed = false
            name = ""
            step = .intro
        }
    }

    private var kept: String {
        if !model.isUnderAge {
            // Not once the account has been deleted from here.
            let entries = if case .ready = model.account { " Your entries are still on this iPhone." } else { "" }
            return "Your iPhone's age range says you're younger.\(entries) If that's wrong, change it in Settings > your name > Personal Information > Age Range for Apps, then open \(appName) again."
        }
        if !model.isUnderAgeAccountKept {
            return "We didn't keep what you just entered. If you already have an account, or picked the wrong year, contact us."
        }
        // Signed out without a deletion: the app can no longer do it.
        return model.account == .signedOut
            ? "Your email may still be on our server. Ask us to delete it."
            : "Your email is still on our server. We'll keep trying to delete it."
    }

    private var notYet: some View {
        Page(centred: true) {
            Heading("Not yet.")
            Muted("\(appName) is for people 14 and older. \(kept)")
        } footer: {
            Button("Contact") { page = .contact }.buttonStyle(.app(.secondary))
            // Held with an account: the You tab, where this normally is, is out of reach.
            if !model.isUnderAge, case .ready = model.account {
                Button("Delete account") { deleting = true }.buttonStyle(.app(.quiet))
            }
        }
    }
}

/// First launch: the example day fills in, one mark after another.
private struct ExampleDay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    private let marks = [(10, false), (13, true), (18, false), (21, true)].map {
        DayMark(occurredAt: $0.0 * 3600, utcOffset: 0, approached: $0.1, late: false)
    }

    var body: some View {
        DayLine(marks: reduceMotion ? marks : Array(marks.prefix(shown)), label: "Example day")
            .task {
                while !reduceMotion && shown < marks.count {
                    do { try await Task.sleep(for: .seconds(0.09)) } catch { return }
                    withAnimation(.quick) { shown += 1 }
                }
            }
    }
}

private struct BirthDateStep: View {
    @Environment(AppModel.self) private var model
    /// The date from before, as "yyyy-MM-dd", or empty.
    let given: String
    let back: () -> Void
    let leave: () -> Void
    let next: (String) -> Void
    @State private var day = 0
    @State private var month = 0
    @State private var year = 0
    @State private var error: String?

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August",
                                 "September", "October", "November", "December"]

    var body: some View {
        let thisYear = Calendar(identifier: .gregorian)
            .component(.year, from: Date(timeIntervalSince1970: Double(model.device.now())))
        Page {
            Heading("When were you born?")
            Muted("It can't be changed later. Friends never see it.")
            picker("Day", value: day == 0 ? nil : "\(day)", selection: $day, options: (1...31).map { ($0, "\($0)") })
                .padding(.top, 12)
            picker("Month", value: month == 0 ? nil : Self.months[month - 1], selection: $month,
                   options: Self.months.enumerated().map { ($0.offset + 1, $0.element) })
            picker("Year", value: year == 0 ? nil : String(year), selection: $year,
                   options: stride(from: thisYear, through: thisYear - 100, by: -1).map { ($0, String($0)) })
            ErrorText(text: error)
        } footer: {
            Button("Continue", action: check)
                .buttonStyle(.app())
                .disabled(day == 0 || month == 0 || year == 0)
            // Once signed in, the way back is out of that account.
            if model.account == .signedOut {
                Button("Back", action: back).buttonStyle(.app(.quiet))
            } else {
                Button("Use another email", action: leave).buttonStyle(.app(.quiet))
            }
        }
        .onAppear(perform: fill)
    }

    private func picker(_ title: String, value: String?, selection: Binding<Int>,
                        options: [(Int, String)]) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
        } label: {
            HStack {
                Text(value ?? title).foregroundStyle(value == nil ? Color.muted : Color.ink)
                Spacer()
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
            }
            .field()
            .contentShape(Rectangle())
        }
        .accessibilityLabel(value.map { "\(title), \($0)" } ?? title)
        .accessibilityIdentifier("birth\(title)")
        // Voice Control needs the word on screen, which is the value once one is picked.
        .accessibilityInputLabels(value.map { [$0, title] } ?? [title])
        // The complaint was about the old date.
        .onChange(of: selection.wrappedValue) { error = nil }
    }

    private func fill() {
        let parts = given.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, year == 0 else { return }
        (year, month, day) = (parts[0], parts[1], parts[2])
    }

    private func check() {
        let before = error
        let calendar = Calendar(identifier: .gregorian)
        let parts = DateComponents(calendar: calendar, year: year, month: month, day: day)
        guard parts.isValidDate else {
            let message = "That date doesn't exist. Check the day and month."
            sayAgain(message, if: before)
            error = message
            return
        }
        let text = String(format: "%04d-%02d-%02d", year, month, day)
        // Under 14 is remembered by the model, which switches to the stop screen.
        if model.checkBirthDate(text) {
            next(text)
        } else if !model.isUnderAge {
            let message = "That date is in the future. Check the year."
            sayAgain(message, if: before)
            error = message
        }
    }
}

private struct ConsentStep: View {
    @Binding var agreed: Bool
    let open: (LegalPage) -> Void
    let back: () -> Void
    let next: () -> Void

    var body: some View {
        Page {
            Heading("Before you join")
            VStack(spacing: 0) {
                Line { TwoLines(title: "Friends always see", detail: "Your name, score and daily counts, approaches included. They can work out roughly when you log.").padding(.vertical, 8) }
                Line { TwoLines(title: "Friends see only if you post", detail: "That day's times").padding(.vertical, 8) }
                Line { TwoLines(title: "Friends never see", detail: "Contacts, selfies").padding(.vertical, 8) }
            }
            Text("A look or a smile isn't an invitation, and a no or no reply ends it. Under 18, don't approach adults. 18 or over, never approach anyone under 18. Don't follow, record or describe anyone.")
                .padding(.top, 12)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { links }
                VStack(alignment: .leading) { links }
            }
        } footer: {
            Button { agreed.toggle() } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.edge, lineWidth: 2)
                        .background(agreed ? Color.ink : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                        .overlay {
                            if agreed {
                                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Color.base)
                            }
                        }
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                    Text("I agree to the privacy policy, terms and rules")
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(agreed ? "Ticked" : "Not ticked")
            .accessibilityIdentifier("agree")
            Button("Continue", action: next).buttonStyle(.app()).disabled(!agreed)
            Button("Back", action: back).buttonStyle(.app(.quiet))
        }
    }

    @ViewBuilder private var links: some View {
        ForEach([LegalPage.privacy, .terms, .rules, .contact]) { page in
            Button { open(page) } label: {
                Text(page.rawValue).font(.footnote).underline().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private var closedAccount: String {
    "This account was closed. If you think that was wrong, write to \(supportEmail)."
}

private struct EmailStep: View {
    @Environment(AppModel.self) private var model
    @Binding var email: String
    let creating: Bool
    let back: () -> Void
    let contact: () -> Void
    let next: () -> Void
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        Page {
            Heading("What's your email?")
            Muted("We'll send a 6-digit code. No password.")
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
                .field(failed: error != nil)
                .accessibilityIdentifier("emailField")
                .onTapGesture { typing = true }
                .onAppear { typing = true }
                .padding(.top, 12)
            ErrorText(text: error)
        } footer: {
            Button(busy ? "Sending…" : "Send code", action: send)
                .buttonStyle(.app())
                .disabled(busy || !email.contains("@"))
            Button("Back", action: back).buttonStyle(.app(.quiet)).disabled(busy)
            if error != nil { Button("Contact", action: contact).buttonStyle(.app(.quiet)) }
        }
    }

    private func send() {
        guard !busy && email.contains("@") else { return }
        busy = true
        error = nil
        // QuickType adds a space, and the code is checked against what is kept here.
        let sent = email.trimmingCharacters(in: .whitespacesAndNewlines)
        email = sent
        Task {
            do {
                try await model.sendCode(email: sent, creating: creating)
                // The field stays open on a slow network: the code went to the address as it was.
                email = sent
                next()
            } catch BackendError.accountClosed {
                self.error = closedAccount
            } catch {
                self.error = "Couldn't send a code. Check the address and your connection, or wait a minute."
                typing = true
            }
            busy = false
        }
    }
}

private struct CodeStep: View {
    @Environment(AppModel.self) private var model
    let email: String
    let creating: Bool
    let changeEmail: () -> Void
    let setUp: () -> Void
    let contact: () -> Void
    let next: () -> Void
    @State private var code = ""
    /// This email's code was right. An account still loading may be one signed in to before "Change email".
    @State private var accepted = false
    @State private var busy = false
    @State private var error: String?
    @State private var resending = false
    /// Said after "Send a new code", or the tap seems to have done nothing.
    @State private var resent: String?
    @FocusState private var typing: Bool

    var body: some View {
        Page {
            Heading("Check your email")
            Muted(creating ? "We sent a 6-digit code to \(email)."
                  : "If there's an account for \(email), we've sent a 6-digit code.")
            #if DEBUG || DEMO
            if liveServer == nil {
                Muted("This is a demo with no email. The code is \(FakeServer.code).", font: .footnote)
            }
            #endif
            TextField("Code", text: $code)
                .font(.head.monospacedDigit())
                // Digits read one by one; the "Code" placeholder stays as a word.
                .tracking(code.isEmpty ? 0 : 8)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($typing)
                .field(failed: error != nil)
                // The sixth digit, typed or filled from Mail, is enough. Never cut: a paste may have
                // spaces, and App Review's code is longer.
                .onChange(of: code) { _, new in
                    error = nil
                    if new.filter(\.isNumber).count == 6 && !busy { verify() }
                }
                .accessibilityIdentifier("codeField")
                .onTapGesture { typing = true }
                .onAppear { typing = true }
                .padding(.top, 12)
            if let resent { Muted(resent, font: .footnote) }
            ErrorText(text: error)
        } footer: {
            Button(busy ? "Checking…" : "Verify", action: verify)
                .buttonStyle(.app())
                .disabled(busy || code.count < 6)
            Button(resending ? "Sending…" : "Send a new code") {
                resending = true
                resent = nil
                error = nil
                Task {
                    do {
                        try await model.sendCode(email: email, creating: creating)
                        error = nil
                        // The old code no longer works. A spent one stays: Verify retries the loading.
                        if !accepted { code = "" }
                        let note = creating ? "New code sent. Check your spam folder too."
                            : "If there's an account, a new code is on its way. Check your spam folder too."
                        resent = note
                        AccessibilityNotification.Announcement(note).post()
                    } catch BackendError.accountClosed {
                        self.error = closedAccount
                    } catch {
                        self.error = "Couldn't send a code. Check your connection, or wait a minute, then try again."
                    }
                    resending = false
                }
            }
            .buttonStyle(.app(.quiet))
            .disabled(resending)
            // Not while a code is checked: the answer would sign in the address they just left.
            Button("Change email", action: changeEmail).buttonStyle(.app(.quiet)).disabled(busy)
            if !creating {
                Button("Set up a new account", action: setUp).buttonStyle(.app(.quiet)).disabled(busy)
            }
            if error != nil { Button("Contact", action: contact).buttonStyle(.app(.quiet)) }
        }
    }

    private func verify() {
        busy = true
        error = nil
        let sent = code
        Task {
            do {
                if accepted && model.account != .signedOut {
                    // The code works only once. What is missing is the profile, which may
                    // have arrived since, on coming back to the app.
                    if model.account == .loading { await model.refresh() }
                } else {
                    try await model.verify(email: email, code: sent)
                    accepted = true
                }
                // With a profile the app has already moved on.
                if model.account == .needsProfile { next() }
                if model.account == .loading { error = "Couldn't load your account. Check your connection, then tap Verify." }
            } catch BackendError.rejected {
                // Still typing a longer code: the first six digits failing means nothing.
                if code == sent { self.error = "That code didn't match. It may have expired: check it, or send a new one." }
            } catch AccountError.underAge {
                // The stop screen takes over.
            } catch BackendError.accountClosed {
                self.error = closedAccount
            } catch {
                self.error = "Couldn't check the code. Check your connection, or wait a minute, then tap Verify."
            }
            busy = false
            // Corrected while the first one was being checked.
            if !accepted && code != sent && code.filter(\.isNumber).count == 6 { verify() }
        }
    }
}

private struct NameStep: View {
    @Environment(AppModel.self) private var model
    let birthDate: String
    @Binding var name: String
    let back: () -> Void
    let contact: () -> Void
    @State private var busy = false
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        Page {
            Heading("What should friends call you?")
            TextField("Display name", text: $name)
                .textContentType(.nickname)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($typing)
                .field(failed: problem != nil)
                .accessibilityIdentifier("nameField")
                .onTapGesture { typing = true }
                .onAppear { typing = true }
                .padding(.top, 12)
            Muted("Friends see this. So does anyone you send a friend request.", font: .footnote)
            ErrorText(text: problem)
        } footer: {
            finishButton
            // The date can still be corrected until the account is set up.
            Button("Back", action: back).buttonStyle(.app(.quiet)).disabled(busy)
            if error != nil { Button("Contact", action: contact).buttonStyle(.app(.quiet)) }
        }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    /// A greyed-out button alone doesn't say the name is too long.
    private var problem: String? { trimmed.count > 24 ? "Keep it to 24 characters or fewer." : error }

    @ViewBuilder private var finishButton: some View {
        let disabled = busy || !(1...24).contains(trimmed.count)
        let title = busy ? "Setting up…" : "Finish setup"
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.0, *) {
            AgeRangeButton(title: title, disabled: disabled) { finish($0) }
        } else {
            Button(title) { finish(nil) }.buttonStyle(.app()).disabled(disabled)
        }
        #else
        Button(title) { finish(nil) }.buttonStyle(.app()).disabled(disabled)
        #endif
    }

    private func finish(_ band: AgeBand?) {
        busy = true
        error = nil
        Task {
            do {
                try await model.createProfile(name: trimmed, birthDate: birthDate, systemBand: band)
                _ = await model.requestNotifications()
            } catch BackendError.rejected {
                error = "That name can't be used, or the birth date doesn't match. Try another name."
            } catch BackendError.signedOut {
                await model.refresh()
            } catch AccountError.underAge {
                // The stop screen takes over.
            } catch {
                self.error = "Couldn't connect. Check your connection and try again."
            }
            busy = false
        }
    }
}

#if canImport(DeclaredAgeRange)
/// Asks the system for an age range first. Without the entitlement, or when the person
/// declines, the answer is nil and the birth date they entered decides.
@available(iOS 26.0, *)
private struct AgeRangeButton: View {
    @Environment(\.requestAgeRange) private var requestAgeRange
    let title: String
    let disabled: Bool
    let finish: (AgeBand?) -> Void
    /// The system's sheet takes a moment, and a second tap must not ask twice.
    @State private var asking = false

    var body: some View {
        Button(title) {
            asking = true
            Task {
                defer { asking = false }
                // UI tests run the self-declared path; the system sheet can't be driven.
                if isDemoRun { return finish(nil) }
                finish(await sharedBand(requestAgeRange))
            }
        }
        .buttonStyle(.app())
        .disabled(disabled || asking)
    }
}

/// nil when the person declines, on any error, and without the entitlement.
@available(iOS 26.0, *)
@MainActor
private func sharedBand(_ action: DeclaredAgeRangeAction) async -> AgeBand? {
    // The action isn't marked Sendable, but it is only used here.
    nonisolated(unsafe) let request = action
    guard let response = try? await request(ageGates: 14, 18),
          case .sharing(let range) = response else { return nil }
    return ageBand(lower: range.lowerBound, upper: range.upperBound)
}

/// Whether the law where this person lives asks for it. Off the main actor, because the service isn't Sendable.
@available(iOS 26.2, *)
private nonisolated func mustAsk() async -> Bool {
    (try? await AgeRangeService.shared.isEligibleForAgeFeatures) == true
}

/// Asks again at launch and at sign-in where the law requires it, and anywhere while an
/// earlier answer is still holding something back.
@available(iOS 26.2, *)
private struct AgeCheck: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.requestAgeRange) private var requestAgeRange
    @Environment(\.scenePhase) private var scenePhase
    @State private var left = false

    private var user: UserID? {
        if case .ready(let profile) = model.account { profile.id } else { nil }
    }
    private var holding: Bool { model.isAgeHeld || model.isAgeDisputed }

    func body(content: Content) -> some View {
        content
            .task(id: user) { await check() }
            // Back from changing it in Settings. The system's sheet may make the app inactive too,
            // so only a trip to the background asks again.
            .onChange(of: scenePhase) {
                if scenePhase == .background { left = true }
                guard scenePhase == .active, left else { return }
                left = false
                if holding { Task { await check() } }
            }
    }

    private func check() async {
        guard !isDemoRun, user != nil || model.isAgeHeld else { return }
        if !holding {
            guard await mustAsk() else { return }
        }
        if let band = await sharedBand(requestAgeRange) { await model.systemAnswered(band) }
    }
}
#endif

extension View {
    @ViewBuilder func checksAge() -> some View {
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.2, *) { modifier(AgeCheck()) } else { self }
        #else
        self
        #endif
    }
}

/// What a shared age range settles. Anyone it puts under 18 counts as a teenager, so a range that
/// straddles 14, such as 13 to 15, leaves only the 14 floor to the entered birth date.
func ageBand(lower: Int?, upper: Int?) -> AgeBand? {
    if let upper {
        if upper < 14 { return .under14 }
        if upper < 18 { return .teen }
    }
    guard let lower, lower >= 14 else { return nil }
    return lower >= 18 ? .adult : .teen
}

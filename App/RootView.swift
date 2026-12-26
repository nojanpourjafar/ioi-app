import Accessibility
import IOIWire
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) var model
    @Environment(\.scenePhase) var scenePhase
    @State var started = false
    @SceneStorage(codeSentToKey) var codeSentTo = ""

    var body: some View {
        Group {
            if showsTabs {
                // Ready as soon as the saved profile is read, while the network is still being asked.
                MainTabs()
            } else if !started && model.account == .loading && !model.isUnderAge && !model.isAgeHeld {
                Waiting()
            } else {
                Onboarding()
            }
        }
        // Kept by the model, so a link that arrives signed out is offered after sign-up.
        .onOpenURL { url in
            let link = url.scheme == inviteScheme && url.host() == "invite"
            // The web page's address, for when the app is associated with its domain.
            let page = url.scheme == "https" && url.lastPathComponent == "invite.html"
            if link || page { model.openInvite(inviteCode(url.absoluteString) ?? "") }
        }
        .checksAge()
        // VoiceOver starts again at the top of the tabs that replaced sign-in.
        .onChange(of: showsTabs) { _, shown in
            if shown { AccessibilityNotification.ScreenChanged().post() }
        }
        // The code worked. Here, because the sign-up screens may be gone by now.
        .onChange(of: model.account == .signedOut) { _, out in
            if !out { codeSentTo = "" }
        }
        .task {
            await model.start()
            started = true
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active && started { Task { await model.refresh() } }
        }
    }
}

extension RootView {
    private var showsTabs: Bool {
        if case .ready = model.account { !model.isAgeHeld } else { false }
    }
}

/// Set up halfway and no saved profile: the server is asked first, which can take until it times out.
private struct Waiting: View {
    @State private var slow = false

    var body: some View {
        ZStack {
            Color.base.ignoresSafeArea()
            if slow { ProgressView().accessibilityLabel("Loading your account") }
        }
        .task {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            slow = true
        }
    }
}

private struct Invite: Identifiable {
    let id: String
}

private struct MainTabs: View {
    private enum Tab: String, CaseIterable { case today = "Today", friends = "Friends", board = "Board", you = "You" }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.today
    @State private var route: Route?
    /// Bumped to take You back to its first screen.
    @State private var youRoot = 0
    @State private var taps = ReactionTaps()

    var body: some View {
        VStack(spacing: 0) {
            // A ZStack, so the two screens of a cross-fade overlap instead of sharing the height.
            ZStack {
                Group {
                    switch tab {
                    case .today: TodayScreen { route = $0 }
                    case .friends: FriendsScreen(taps: taps)
                    case .board: BoardScreen()
                    case .you: YouScreen { route = $0 }.id(youRoot)
                    }
                }
                .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .motion(tab, .easeOut(duration: 0.15))
            bar
        }
        .background(Color.base.ignoresSafeArea())
        .fullScreenCover(item: $route) { current in
            RouteScreen(route: current) { route = nil }
        }
        .sheet(item: Binding(get: { model.pendingInvite.map { Invite(id: $0) } },
                             set: { if $0 == nil { model.closeInvite() } })) { InviteScreen(received: $0.id) }
        .onChange(of: model.openEntry, initial: true) { open() }
        .onChange(of: model.openRecap, initial: true) { openRecap() }
    }

    /// A tapped "Finish your entry?" notification.
    private func open() {
        // Replacing a cover would lose what is half typed in it. Finish on Today still leads there.
        if route != nil { return model.openEntry = nil }
        guard let id = model.openEntry, let entry = model.entries.first(where: { $0.id == id }) else { return }
        model.openEntry = nil
        route = model.step(entry).map { .followUp(id, $0) } ?? .detail(id)
    }

    /// A tapped "Your day is ready" note. Like `open`, it replaces no cover.
    private func openRecap() {
        guard let day = model.openRecap else { return }
        model.openRecap = nil
        if route == nil && model.entries.contains(where: { model.day(of: $0) == day }) { route = .recap(day) }
    }

    private var bar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.divider).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button {
                        if item == .you && tab == .you { youRoot += 1 }
                        tab = item
                    } label: {
                        Text(item.rawValue)
                            .font(item == tab ? .footnote.bold() : .footnote)
                            .foregroundStyle(item == tab ? Color.ink : Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == tab ? .isSelected : [])
                    // Someone is waiting for an answer.
                    .overlay(alignment: .top) {
                        if item == .friends && !model.requests.isEmpty {
                            Circle().fill(Color.ink).frame(width: 6, height: 6).padding(.top, 10)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityValue(item == .friends && !model.requests.isEmpty
                        ? "Someone is waiting" : "")
                    .accessibilityShowsLargeContentViewer()
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isTabBar)
        }
    }
}

import IOIWire
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) var model
    @Environment(\.scenePhase) var scenePhase
    @State var started = false
    /// An opened invite link, kept here so one that arrives signed out is offered after sign-in. Memory only.
    @State private var invite: Invite?

    var body: some View {
        Group {
            if case .ready = model.account {
                // Ready as soon as the saved profile is read, while the network is still being asked.
                MainTabs(invite: $invite)
            } else if !started && model.account == .loading && !model.isUnderAge {
                Color.base.ignoresSafeArea()
            } else {
                Onboarding()
            }
        }
        .onOpenURL { url in
            if url.scheme == inviteScheme, url.host() == "invite" { invite = Invite(id: url.lastPathComponent) }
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

private struct Invite: Identifiable {
    let id: String
}

private struct MainTabs: View {
    private enum Tab: String, CaseIterable { case today = "Today", friends = "Friends", board = "Board", you = "You" }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.today
    @State private var route: Route?
    @Binding var invite: Invite?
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
                    case .you: YouScreen { route = $0 }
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
        .sheet(item: $invite) { InviteScreen(received: $0.id) }
        .onChange(of: model.openEntry, initial: true) { open() }
    }

    /// A tapped "Finish your entry?" notification.
    private func open() {
        guard let id = model.openEntry, let entry = model.entries.first(where: { $0.id == id }) else { return }
        model.openEntry = nil
        route = model.step(entry).map { .followUp(id, $0) } ?? .detail(id)
    }

    private var bar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.divider).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        Text(item.rawValue)
                            .font(item == tab ? .footnote.bold() : .footnote)
                            .foregroundStyle(item == tab ? Color.ink : Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item == tab ? .isSelected : [])
                    .accessibilityShowsLargeContentViewer()
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

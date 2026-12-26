import Accessibility
import IOICore
import IOIWire
import SwiftUI
import UIKit
import SwiftUI
import UIKit

/// A friend's posted day, to play back. Their entries carry no contact or selfie.
struct FriendPlayback: Identifiable {
    let recap: FriendRecap
    var id: String { "\(recap.owner.id.raw)-\(recap.day)" }
}

extension AppModel {
    /// Nobody would see a post: friends have loaded and there are none, or they are off.
    var hasNobodyToPostTo: Bool { isAgeDisputed || (socialUpdatedAt != nil && friends.isEmpty) }

    /// Nil when last week has nothing to show.
    var lastWeek: WeekReplay? {
        guard case .ready(let profile) = account else { return nil }
        return WeekReplay(today: today, name: profile.name, mine: entries.compactMap(\.shared),
                          feed: feed, blocked: Set(blocked.map(\.id)))
    }
}

/// What Today's one play button plays.
enum PlayOffer: Equatable {
    case today, yesterday, lastWeek

    /// Today's own film comes first. From Monday to Wednesday an empty day offers last week instead,
    /// unless yesterday has something that film can't give: it isn't part of that week (Tuesday,
    /// Wednesday), or there are friends to post it to (Monday).
    static func on(_ today: Int, loggedToday: Bool, loggedYesterday: Bool, hasFriends: Bool,
                   hasLastWeek: Bool) -> PlayOffer {
        if loggedToday { return .today }
        let monday = weekStart(ofDay: today)
        guard hasLastWeek, today - monday <= 2 else { return .yesterday }
        return loggedYesterday && (today > monday || hasFriends) ? .yesterday : .lastWeek
    }
}

extension View {
    /// Last week's film, over Today or Friends.
    func weekCover(_ week: Binding<WeekReplay?>) -> some View {
        fullScreenCover(item: week) { replay in
            RecapCover(week: replay) { week.wrappedValue = nil }
        }
    }
}

/// My own recap: play, post and share. Also last week's, which can't be posted.
struct RecapCover: View {
    @Environment(AppModel.self) var model
    var day = 0
    var week: WeekReplay?
    let close: () -> Void
    @State var shared: SharedFile?
    @State var exporting: Task<Void, Never>?
    @State var written = 0.0
    @State var message: String?
    @State var selfies: [IOIID: Image] = [:]

    var body: some View {
        if let script = week?.screen ?? RecapScript(entries: model.recap(day: day), day: day, name: name) ?? quiet {
            // A week's file is only ever my own, whatever is on screen. A quiet card isn't posted or shared.
            let file: RecapScript? = week != nil ? week?.export : script.quiet == nil ? script : nil
            RecapPlayer(script: script, selfies: week == nil ? selfies : [:],
                        onPost: week == nil && script.quiet == nil && !model.hasNobodyToPostTo && !model.isPosted(day: day)
                            ? { post() } : nil,
                        // Also with no friends left: one added later would see the day.
                        onUnpost: week == nil && model.isSharing(day: day) ? { unpost() } : nil,
                        onShare: file.map { file in { share(file) } },
                        shareTitle: week?.screen.week?.group == true ? "Share my week" : "Share",
                        onClose: { exporting?.cancel(); close() })
                // An entry that arrives from the watch while this is open starts it again, with its own tune.
                .id(script.summary)
                // A tapped notification can replace this screen without Close.
                .onDisappear { exporting?.cancel() }
                .task(id: selfieFiles) { await loadSelfies(selfieFiles) }
                .overlay {
                    if exporting != nil { preparing }
                }
                .sheet(item: $shared, onDismiss: RecapExporter.removeFiles) { ShareSheet(url: $0.url) }
                .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                    Button("OK") {}
                }
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }

    /// Covers the player, so nothing underneath can be tapped while the video is made.
    private var preparing: some View {
        ZStack {
            Color.base.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 16) {
                ExportProgress(written: $written)
                Button("Cancel") { exporting?.cancel() }.buttonStyle(.app(.secondary, compact: true))
            }
            .padding(24)
            .foregroundStyle(Color.ink)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    /// Only a day that is over can be a quiet one.
    private var quiet: RecapScript? {
        day < model.today ? RecapScript(quiet: day, name: name, mine: model.entries.compactMap(\.shared)) : nil
    }

    private var name: String {
        if case .ready(let profile) = model.account { profile.name } else { "" }
    }

    private var selfieFiles: [IOIID: URL] {
        var files: [IOIID: URL] = [:]
        for entry in model.entries where model.day(of: entry) == day { files[entry.id] = model.selfieURL(entry) }
        return files
    }

    /// Small copies, decoded off the main thread: a full-size one costs 6 MB, and its decode stalls the film.
    private func loadSelfies(_ files: [IOIID: URL]) async {
        var images: [IOIID: Image] = [:]
        for (id, url) in files {
            guard let full = UIImage(contentsOfFile: url.path), full.size.width > 0, full.size.height > 0 else { continue }
            // The short side still has three pixels for each point of the frame on the largest iPhone.
            let scale = min(1, 512 / min(full.size.width, full.size.height))
            let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
            if let small = await full.byPreparingThumbnail(ofSize: size) { images[id] = Image(uiImage: small) }
        }
        selfies = images
    }

    private func post() {
        Task {
            guard await model.postDay(day) else {
                message = "Couldn't save that, so it isn't posted yet. Free up some space and try again."
                return
            }
            // Taken back while it was being sent: that has its own message.
            guard model.isSharing(day: day) else { return }
            let ids = Set(model.entries.filter { model.day(of: $0) == day }.map(\.id))
            message = Self.postedMessage(day: ids, refused: model.sync.refused, waiting: model.sync.waiting,
                                         unsaved: model.sync.saveFailed, early: model.early)
        }
    }

    private func unpost() {
        Task { message = Self.unpostedMessage(await model.unpostDay(day)) }
    }

    static func unpostedMessage(_ result: UnpostResult) -> String {
        switch result {
        case .done:
            "Friends can't see this day's times now. Someone may have seen them already. Your counts still show."
        case .waiting: "Not hidden yet. Friends can still see it until this iPhone can connect."
        case .unsaved: "Couldn't save that, so friends can still see it. Free up some space and try again."
        }
    }

    /// What to say after posting. A refused entry has left `waiting`, so both are looked at.
    /// Nothing is sent until it is saved, so on a full phone it is not the connection that is waited for.
    static func postedMessage(day: Set<IOIID>, refused: [IOIID], waiting: Set<IOIID>, unsaved: Bool = false,
                              early: Set<IOIID> = []) -> String {
        let lost = day.intersection(refused)
        let pending = day.subtracting(lost).intersection(waiting)
        let late = !pending.isEmpty
        // Not the connection: those go once their time has passed.
        let clock = late && pending.isSubset(of: early)
        if unsaved && late { return "Couldn't save that, so it isn't posted yet. Free up some space and try again." }
        if lost.isEmpty && clock {
            return pending == day ? "Not posted yet: this iPhone's clock was ahead. It will post later."
                : "Some of it isn't posted yet: this iPhone's clock was ahead. It will post later."
        }
        if lost.isEmpty { return late ? "Not posted yet. It will post once it can connect." : "Posted to friends" }
        if lost == day { return "Couldn't post it. It stays on this iPhone." }
        if clock { return "Some of it couldn't be posted. The rest will post later." }
        return late ? "Some of it couldn't be posted. The rest will post once it can connect."
            : "Some of it couldn't be posted."
    }

    private func share(_ script: RecapScript) {
        guard exporting == nil else { return }
        written = 0
        exporting = Task {
            // A phone that locks halfway loses the encoder.
            UIApplication.shared.isIdleTimerDisabled = true
            defer {
                exporting = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            var file: URL?
            do {
                file = try await RecapExporter.video(script) { written = $0 }
            } catch is CancellationError {
                return
            } catch {
                // The still picture is the fallback when video can't be written.
                file = try? RecapExporter.stillImage(script)
            }
            // Cancelled or closed just as it finished: don't open the share sheet.
            guard !Task.isCancelled else { return RecapExporter.removeFiles() }
            if let file { shared = SharedFile(url: file) } else { message = "Couldn't make the file. Try again." }
        }
    }
}

/// Reads the progress itself, so each step doesn't rebuild the recap behind it and reload its selfies.
private struct ExportProgress: View {
    @Binding var written: Double

    var body: some View {
        ProgressView("Preparing your video", value: written).tint(.ink).frame(maxWidth: 240)
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct FriendRecapCover: View {
    let playback: FriendPlayback
    let close: () -> Void

    var body: some View {
        if let script = RecapScript(entries: playback.recap.entries, day: playback.recap.day,
                                    name: playback.recap.owner.name) {
            RecapPlayer(script: script, onPost: nil, onShare: nil, onClose: close)
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }
}

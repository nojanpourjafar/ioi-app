import IOIBackend
import IOICore
import IOIPrivate
import IOIWire
import XCTest
@testable import IOIApp

@MainActor
final class AppDataTests: XCTestCase {
    /// One phone: its disk, clock and server survive relaunches.
    @MainActor
    struct Phone {
        let backend = StubBackend()
        let disk = MemoryDisk()
        let device = StubDevice()
        let coder = testCoder()

        func launch() async -> AppModel {
            let model = AppModel(backend: backend, disk: disk, coder: coder, device: device,
                                 newInstallSignsOut: true)
            await model.start()
            return model
        }

        func signIn(_ model: AppModel, _ name: String = "alice") async throws {
            backend.nextUser = UserID(raw: name)
            try await model.verify(email: "\(name)@example.com", code: "1")
            if model.account == .needsProfile {
                try await model.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            }
            await model.upload()
        }

        func watchEntry(_ id: String, at: Int, deleted: Bool = false) throws -> [UInt8] {
            try coder.encode(Entry(id: IOIID(raw: id), occurredAt: at, loggedAt: at, utcOffset: 0,
                                   source: .watch, deleted: deleted))
        }
    }

    private func logged(_ result: LogResult, file: StaticString = #filePath, line: UInt = #line) -> IOIID {
        if case .logged(let entry) = result { return entry.id }
        XCTFail("not logged: \(result)", file: file, line: line)
        return IOIID(raw: "")
    }

    func testAPostThatCantBeSavedIsNeverSent() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        _ = logged(model.log())
        await model.upload()
        phone.disk.full = true
        let posted = await model.postDay(model.today)
        XCTAssertFalse(posted)
        XCTAssertFalse(model.isSharing(day: model.today))
        phone.disk.full = false
        await model.upload()
        XCTAssertFalse(phone.backend.upserts.contains { $0.1.posted })
    }

    func testAChangeMadeAndUndoneDuringAnUploadStillGoesOut() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        _ = logged(model.log())
        phone.device.time += 60
        _ = logged(model.log())
        await model.upload()
        let day = model.today
        var calls = 0
        phone.backend.duringUpsert = {
            calls += 1
            guard calls == 2 else { return }
            // The first is in. Taken back and posted again while the second is on its way.
            let stop = Task { await model.unpostDay(day) }
            while model.isSharing(day: day) { await Task.yield() }
            let again = Task { await model.postDay(day) }
            while !model.isPosted(day: day) { await Task.yield() }
            _ = (stop, again)
        }
        await model.postDay(day)
        XCTAssertEqual(model.sync.waiting, [])
    }

    func testAnEntryTheServerCallsTooEarlyWaitsAndGoesLater() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.tooEarly = true
        let id = logged(model.log())
        await model.upload()
        XCTAssertEqual(model.sync.waiting, [id])
        XCTAssertEqual(model.sync.refused, [])
        XCTAssertFalse(model.sync.offline)
        phone.backend.tooEarly = false
        await model.upload()
        XCTAssertEqual(model.sync.waiting, [])
        XCTAssertEqual(phone.backend.upserts.map { $0.1.id }, [id])
    }

    func testAnEarlyEntryIsNamedAndUnpostingItNeedsNoConnection() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.tooEarly = true
        let id = logged(model.log())
        await model.postDay(model.today)
        XCTAssertEqual(model.early, [id])
        var result = await model.unpostDay(model.today)
        XCTAssertEqual(result, .done)
        // With the answer lost, it is no longer known that the server lacks it.
        await model.postDay(model.today)
        phone.backend.tooEarly = false
        phone.backend.offline = true
        result = await model.unpostDay(model.today)
        XCTAssertEqual(result, .waiting)
        XCTAssertEqual(model.early, [])
    }

    func testTheWatchHearsNoCountWhileTheAccountsFileCantBeRead() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        _ = logged(model.log())
        await model.upload()
        phone.disk.locked = ["accounts/alice/state"]
        let before = phone.device.watch.count
        let locked = await phone.launch()
        locked.tellWatch()
        XCTAssertEqual(phone.device.watch.count, before)
    }

    func testAnInviteOutlastsUseAnotherEmail() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await model.verify(email: "typo@example.com", code: "1")
        XCTAssertEqual(model.account, .needsProfile)
        model.openInvite("ABCDEFGHJK")
        try await model.signOut()
        XCTAssertEqual(model.pendingInvite, "ABCDEFGHJK")
    }

    func testTheEveningNoteIsOffUntilAskedForAndOnlyForADayWithAnEntry() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let today = model.today
        let tonight = phone.device.time + 8 * 3600 + 1800
        let first = logged(model.log(at: phone.device.time - 3600))
        XCTAssertEqual(phone.device.evening, [:])
        XCTAssertEqual(phone.device.permissionRequests, 0)
        var done = await model.setEveningNote(true)
        XCTAssertTrue(done)
        XCTAssertEqual(phone.device.evening, [today: tonight])
        let second = logged(model.log())
        model.delete(first)
        XCTAssertEqual(phone.device.evening, [today: tonight])
        model.delete(second)
        XCTAssertEqual(phone.device.evening, [:])
        phone.device.time += 60
        _ = logged(model.log())
        XCTAssertEqual(phone.device.evening, [today: tonight])
        done = await model.setEveningNote(false)
        XCTAssertTrue(done)
        XCTAssertEqual(phone.device.evening, [:])
        // The next day has nothing on it.
        done = await model.setEveningNote(true)
        phone.device.time += 86400
        model.tellWatch()
        XCTAssertNil(phone.device.evening[today + 1])
    }

    func testTurningTheEveningNoteOffAfterFlyingWestDropsTheOneSet() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        // 05:00 in a zone far east, so the day has just begun there.
        phone.device.offset = 14 * 3600
        phone.device.time += 3 * 3600
        await model.setEveningNote(true)
        _ = logged(model.log())
        XCTAssertEqual(phone.device.evening.count, 1)
        phone.device.offset = -10 * 3600
        await model.setEveningNote(false)
        XCTAssertTrue(phone.device.evening.isEmpty)
    }

    func testAFullPhoneIsNotTakenForNotificationsBeingOff() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.disk.full = true
        let done = await model.setEveningNote(true)
        XCTAssertTrue(done)
        XCTAssertTrue(model.sync.saveFailed)
    }

    func testNoEveningNoteAfterHalfPastEightOrWithNotificationsOff() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.device.allowsNotifications = false
        var done = await model.setEveningNote(true)
        XCTAssertFalse(done)
        XCTAssertFalse(model.eveningNote)
        phone.device.allowsNotifications = true
        phone.device.time += 8 * 3600 + 1800
        _ = logged(model.log())
        done = await model.setEveningNote(true)
        XCTAssertTrue(done)
        XCTAssertFalse(model.canHearTonight)
        XCTAssertEqual(phone.device.evening, [:])
    }

    func testTheEveningNoteGoesAtSignOutAndAgeHoldAndTheChoiceStaysWithTheAccount() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        await model.setEveningNote(true)
        _ = logged(model.log())
        XCTAssertEqual(phone.device.evening.count, 1)
        await model.systemAnswered(.under14)
        XCTAssertEqual(phone.device.evening, [:])
        await model.systemAnswered(.adult)
        XCTAssertEqual(phone.device.evening.count, 1)
        try await model.signOut()
        XCTAssertEqual(phone.device.evening, [:])
        try await phone.signIn(model, "carol")
        XCTAssertFalse(model.eveningNote)
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertTrue(model.eveningNote)
        XCTAssertEqual(phone.device.evening.count, 1)
        try await model.deleteAccount()
        XCTAssertEqual(phone.device.evening, [:])
    }

    func testAPromptIsGoneBeforeTheDeletionIsSaved() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        var prompts: [IOIID]?
        phone.disk.onWrite = { [device = phone.device] in
            if $0.hasSuffix("/state") && prompts == nil { prompts = device.unnotified }
        }
        model.delete(id)
        XCTAssertEqual(prompts, [id])
    }

    func testTheEveningNoteIsGoneBeforeTheDeletionIsSaved() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        await model.setEveningNote(true)
        let id = logged(model.log())
        XCTAssertEqual(phone.device.evening.count, 1)
        var notes: Int?
        phone.disk.onWrite = { [device = phone.device] in
            if $0.hasSuffix("/state") && notes == nil { notes = device.evening.count }
        }
        model.delete(id)
        XCTAssertEqual(notes, 0)
    }

    func testASelfieLeftByAKillIsRemovedLater() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let kept = logged(model.log())
        phone.device.time += 60
        let deleted = logged(model.log())
        XCTAssertTrue(model.setSelfie(kept, jpeg: [1]))
        XCTAssertTrue(model.setSelfie(deleted, jpeg: [2]))
        model.delete(deleted)
        // As after a kill between saving the entries and removing the files.
        let folder = "accounts/alice/selfies"
        for name in ["\(kept.raw)-1.jpg", "\(deleted.raw)-1.jpg", "unknown-1.jpg"] {
            try phone.disk.write("\(folder)/\(name)", [3], .sealed)
        }
        await model.upload()
        let named = model.entries.compactMap { model.selfiePath($0) }
        XCTAssertEqual(phone.disk.list(folder).sorted(), (named + ["\(folder)/unknown-1.jpg"]).sorted())
    }

    func testPastedNumbersAreCleaned() async throws {
        // As iPhone's Contacts copies them: direction marks around, no-break spaces inside.
        XCTAssertEqual(validContact(.number, "\u{202D}+1\u{A0}(604)\u{A0}555\u{2011}0142\u{202C}"), "+16045550142")
        XCTAssertEqual(validContact(.instagram, "\u{2068}@sam.example\u{2069}"), "sam.example")
        XCTAssertNil(validContact(.number, "\u{202D}call me\u{202C}"))
        XCTAssertEqual(validContact(.number, "+٩٧١ ٥٠ ١٢٣ ٤٥٦٧"), "+971501234567")
        XCTAssertNil(validContact(.number, "+1 604 555 0142 5"  + "000000"))
    }

    func testAnInviteLinkIsKeptThroughSignUpAndOfferedOnce() async throws {
        let phone = Phone()
        let model = await phone.launch()
        model.openInvite("ABCDEFGHJK")
        // Closed and opened again before signing up.
        let again = await phone.launch()
        XCTAssertEqual(again.pendingInvite, "ABCDEFGHJK")
        try await phone.signIn(again)
        XCTAssertEqual(again.pendingInvite, "ABCDEFGHJK")
        XCTAssertFalse(phone.backend.sent.contains { $0.hasPrefix("redeem") }, "nothing goes without a tap")
        again.closeInvite()
        let later = await phone.launch()
        XCTAssertNil(later.pendingInvite)
    }

    func testSigningOutDropsAnOpenedInvite() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        model.openInvite("ABCDEFGHJK")
        try await model.signOut()
        try await phone.signIn(model, "carol")
        XCTAssertNil(model.pendingInvite)
    }

    func testAnOldInviteAndAnUnderAgeOneAreNotOffered() async throws {
        let phone = Phone()
        let model = await phone.launch()
        model.openInvite("ABCDEFGHJK")
        phone.device.time += 7 * 86400 - 1
        XCTAssertEqual(model.pendingInvite, "ABCDEFGHJK")
        phone.device.time += 1
        XCTAssertNil(model.pendingInvite)
        model.openInvite("ABCDEFGHJK")
        XCTAssertFalse(model.checkBirthDate("2020-01-01"))
        XCTAssertNil(model.pendingInvite)
        model.openInvite("ABCDEFGHJK")
        XCTAssertNil(model.pendingInvite)
    }

    func testTheSameInviteIsSentOnce() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        XCTAssertFalse(model.hasSentInvite)
        phone.backend.failing = ["redeem"]
        do {
            try await model.redeemInvite(code: "ABCDEFGHJK")
            XCTFail("the failure was lost")
        } catch {}
        XCTAssertFalse(model.hasSentInvite)
        phone.backend.failing = []
        try await model.redeemInvite(code: "ABCDEFGHJK")
        // The link again, after a relaunch.
        let again = await phone.launch()
        XCTAssertTrue(again.hasSentInvite)
        try await again.redeemInvite(code: "ABCDEFGHJK")
        XCTAssertEqual(phone.backend.sent.filter { $0.hasPrefix("redeem") }.count, 2)
        try await again.signOut()
        XCTAssertFalse(again.hasSentInvite)
    }

    func testARequestIsOverOnceTheFriendIsGone() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        try await model.redeemInvite(code: "ABCDEFGHJK")
        phone.backend.friendList = [Profile(id: UserID(raw: "sam"), name: "Sam")]
        await model.refreshSocial()
        XCTAssertTrue(model.hasSentInvite)
        phone.backend.friendList = []
        await model.refreshSocial()
        XCTAssertFalse(model.hasSentInvite)
    }

    func testInviteCodesAreReadFromOutsideText() async throws {
        for text in ["ABCDEFGHJK", " abcde fghjk\n", "ABCDE-FGHJK", "ioi://invite/abcdefghjk",
                     "https://example.org/invite.html#ABCDEFGHJK",
                     inviteMessage(code: "ABCDEFGHJK", app: "IOI", page: ""),
                     inviteMessage(code: "ABCDEFGHJK", app: "IOI", page: "https://example.org/invite.html")] {
            XCTAssertEqual(inviteCode(text), "ABCDEFGHJK", text)
        }
        for text in ["", "ABCDEFGHJ", "ABCDEFGHJKL", "ABCDE<FGHJK", "ABCDEFGHJ\u{e9}", "ioi://invite/",
                     "ioi://invite/../../x", "ioi://invite/ABCDEFGHJKLMNOP", "https://example.org/ABCDEFGHJK"] {
            XCTAssertNil(inviteCode(text), text)
        }
    }

    // A2: offline on the watch, delivered twice and late.
    func testWatchEntryArrivesOnceWithItsOriginalTime() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let made = phone.device.time
        phone.device.time += 3 * 3600
        let bytes = try phone.watchEntry("w1", at: made)
        model.receive(bytes)
        model.receive(bytes)
        XCTAssertEqual(model.entries.count, 1)
        XCTAssertEqual(model.entries.first?.occurredAt, made)
        XCTAssertEqual(phone.device.notified, [IOIID(raw: "w1")])
        XCTAssertEqual(phone.device.watch.last?.count, 1)
        XCTAssertEqual(phone.device.watch.last?.lastLoggedAt, made)
        // Saved before returning: a fresh launch has it.
        let again = await phone.launch()
        XCTAssertEqual(again.entries.map(\.id.raw), ["w1"])
        await again.upload()
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 1)
    }

    func testNoReminderForAWatchEntryTooOldToFinish() async throws {
        let phone = Phone()
        let model = await phone.launch()
        let made = phone.device.time
        phone.device.time += editWindow + 1
        model.receive(try phone.watchEntry("late", at: made))
        XCTAssertEqual(model.entries.map(\.id.raw), ["late"])
        XCTAssertEqual(phone.device.notified, [])
    }

    // Deleting one of two accounts used to strand what the watch logged before the next sign-in.
    func testWatchEntriesLoggedAfterADeletionReachTheNextAccount() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        try await model.signOut()
        try await phone.signIn(model, "bob")
        try await model.deleteAccount()
        phone.device.time += 100
        model.receive(try phone.watchEntry("w1", at: phone.device.time))
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.map(\.id.raw), ["w1"])
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 1)
    }

    func testNothingIsSentBeforeItIsSaved() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.disk.full = true
        _ = logged(model.log())
        await model.upload()
        XCTAssertTrue(phone.backend.upserts.isEmpty)
        phone.disk.full = false
        await model.upload()
        XCTAssertEqual(phone.backend.upserts.count, 1)
    }

    func testAnEntryMadeDuringAnUploadWaitsUntilItIsSaved() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.duringUpsert = {
            phone.backend.duringUpsert = nil
            phone.disk.full = true
            phone.device.time += 60
            model.log()
        }
        _ = logged(model.log())
        await model.upload()
        XCTAssertEqual(phone.backend.upserts.count, 1)
    }

    func testADeletionThatCannotBeSavedKeepsTheSelfieAndContact() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .instagram, "sam")
        model.setSelfie(id, jpeg: [1])
        phone.disk.full = true
        model.delete(id)
        await model.upload()
        phone.disk.full = false
        model = await phone.launch()
        let entry = try XCTUnwrap(model.entries.first)
        let selfie = try XCTUnwrap(model.selfiePath(entry))
        XCTAssertNotNil(phone.disk.files[selfie])
        XCTAssertEqual(model.contact(id)?.value, "sam")
        // Saved on a second try, without a relaunch, both go.
        phone.disk.full = true
        model.delete(id)
        phone.disk.full = false
        await model.upload()
        XCTAssertFalse(phone.disk.files.keys.contains { $0.contains("selfies/") })
        XCTAssertNil(model.contact(id))
    }

    func testAContactThatCouldNotBeErasedAfterNoIsErasedLater() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .instagram, "sam")
        model.forgetContacts()
        phone.disk.locked = ["accounts/alice/contacts"]
        model.answer(id, approached: .no)
        await model.upload()
        phone.disk.locked = []
        await model.upload()
        XCTAssertNil(model.contact(id))
    }

    func testDeletingAllContactsWorksOnAFullDisk() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .instagram, "sam")
        phone.disk.full = true
        model.deleteAllContacts()
        XCTAssertNil(model.contact(id))
    }

    func testAnEntryRefusedWhenSentAgainLosesItsPrompt() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let bytes = try phone.watchEntry("w1", at: phone.device.time)
        phone.disk.full = true
        model.receive(bytes)
        phone.disk.full = false
        model = await phone.launch()
        _ = logged(model.log())
        model.receive(bytes)
        XCTAssertEqual(phone.device.unnotified, [IOIID(raw: "w1")])
    }

    func testSavingAnotherAccountsEntryDoesNotHideAFailedSave() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let early = try phone.watchEntry("w1", at: phone.device.time)
        phone.device.time += 60
        try await model.signOut()
        try await phone.signIn(model, "bob")
        phone.disk.full = true
        _ = logged(model.log())
        phone.disk.full = false
        model.receive(early)
        XCTAssertTrue(model.sync.saveFailed)
    }

    func testAnAccountChangeThatCouldNotBeSavedIsSavedLater() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        try await model.signOut()
        phone.disk.full = true
        try await phone.signIn(model, "bob")
        phone.disk.full = false
        await model.refresh()
        phone.device.time += 100
        let bytes = try phone.watchEntry("w1", at: phone.device.time)
        phone.device.time += 100
        model = await phone.launch()
        model.receive(bytes)
        XCTAssertEqual(model.entries.map(\.id.raw), ["w1"])
    }

    func testRefusedAndUndoneWatchEntries() async throws {
        let phone = Phone()
        let model = await phone.launch()
        let start = phone.device.time
        model.receive(try phone.watchEntry("a", at: start))
        model.receive(try phone.watchEntry("b", at: start + 10))
        XCTAssertEqual(model.entries.map(\.id.raw), ["a"])
        model.receive(try phone.watchEntry("a", at: start, deleted: true))
        model.receive(try phone.watchEntry("a", at: start))
        model.receive(try phone.watchEntry("../x", at: start + 100))
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(phone.device.notified.count, 1)
        XCTAssertEqual(phone.device.watch.last?.count, 0)
    }

    func testWatchEntryIsConfirmedOnlyOnceSaved() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let start = phone.device.time
        let bytes = try phone.watchEntry("a", at: start)
        phone.disk.full = true
        model.receive(bytes)
        XCTAssertEqual(phone.device.confirmed, [])
        phone.disk.full = false
        phone.disk.locked = ["index", "accounts/alice/state"]
        model = await phone.launch()
        model.receive(bytes)
        XCTAssertEqual(phone.device.confirmed, [])
        phone.disk.locked = []
        model.receive(bytes)
        model.receive(bytes)
        XCTAssertEqual(phone.device.confirmed, ["a"])
        XCTAssertEqual(model.entries.map(\.id.raw), ["a"])
        // A refused entry and an undo are confirmed too, and the list outlives a relaunch.
        model.receive(try phone.watchEntry("b", at: start + 10))
        model.receive(try phone.watchEntry("a", at: start, deleted: true))
        XCTAssertEqual(phone.device.confirmed, ["a", "b", "a!"])
        model = await phone.launch()
        XCTAssertEqual(phone.device.confirmed, ["a", "b", "a!"])
        XCTAssertTrue(model.entries.isEmpty)
    }

    // A3: answers, skips and resume after relaunch.
    func testFollowUpResumesAndLocks() async throws {
        let phone = Phone()
        var model = await phone.launch()
        let id = logged(model.log())
        XCTAssertEqual(model.step(model.entries[0]), .approached)
        XCTAssertTrue(model.answer(id, approached: .yes))
        model = await phone.launch()
        XCTAssertEqual(model.step(model.entries[0]), .gotContact)
        XCTAssertTrue(model.answer(id, gotContact: .yes))
        XCTAssertEqual(model.step(model.entries[0]), .contact)
        XCTAssertEqual(model.setContact(id, .instagram, "not ok!"), .invalid)
        XCTAssertEqual(model.setContact(id, .instagram, " @sam.r_1 "), .saved)
        XCTAssertEqual(model.contact(id)?.value, "sam.r_1")
        XCTAssertNil(model.step(model.entries[0]))
        XCTAssertTrue(model.setSelfie(id, jpeg: [1]))
        XCTAssertNil(model.step(model.entries[0]))
        phone.device.time += 1
        XCTAssertTrue(model.setSelfie(id, jpeg: [2]))
        XCTAssertEqual(phone.disk.files.keys.filter { $0.contains("/selfies/") }.count, 1)
        phone.device.time += editWindow
        XCTAssertFalse(model.answer(id, approached: .no))
        XCTAssertFalse(model.setSelfie(id, jpeg: [3]))
        XCTAssertEqual(model.setContact(id, .number, "+1 (555) 010-2030"), .saved)
        XCTAssertEqual(model.contact(id)?.value, "+15550102030")
    }

    // A4: a planted contact reaches no call, watch message, recap or state file.
    func testContactNeverLeavesThePhone() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        XCTAssertEqual(model.setContact(id, .instagram, "canary_zzz"), .saved)
        await model.postDay(model.today)
        await model.refreshSocial()
        try await model.report(UserID(raw: "bob"), entries: [id], reason: .spam)
        XCTAssertTrue(phone.backend.upserts.contains { $0.1.approached && $0.1.posted })
        XCTAssertFalse(phone.backend.sent.contains { $0.contains("canary") })
        XCTAssertFalse(String(reflecting: model.recap(day: model.today)).contains("canary"))
        let holding = phone.disk.files.filter { String(decoding: $0.value, as: UTF8.self).contains("canary") }
        XCTAssertEqual(Array(holding.keys), ["accounts/alice/contacts"])
        XCTAssertEqual(phone.disk.kinds["accounts/alice/contacts"], .contacts)
        model.answer(id, approached: .no)
        XCTAssertNil(model.contact(id))
    }

    func testStoppingSharingKeepsTheEntriesAndSurvivesBeingOffline() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        let day = model.today
        await model.postDay(day)
        XCTAssertTrue(model.isPosted(day: day))
        phone.backend.networkDown = true
        var result = await model.unpostDay(day)
        XCTAssertEqual(result, .waiting)
        XCTAssertFalse(model.isPosted(day: day))
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, true)
        // Killed before it could connect.
        phone.backend.networkDown = false
        model = await phone.launch()
        await model.upload()
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, false)
        XCTAssertEqual(model.entries.map(\.id), [id])
        await model.postDay(day)
        result = await model.unpostDay(day)
        XCTAssertEqual(result, .done)
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, false)
    }

    func testADayWithMoreLoggedAfterPostingCanStillBeTakenBack() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        let day = model.today
        XCTAssertFalse(model.isSharing(day: day))
        await model.postDay(day)
        phone.device.time += 60
        _ = logged(model.log())
        XCTAssertFalse(model.isPosted(day: day))
        XCTAssertTrue(model.isSharing(day: day))
        let result = await model.unpostDay(day)
        XCTAssertEqual(result, .done)
        XCTAssertFalse(model.isSharing(day: day))
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, false)
    }

    func testAnUnsavedStopSharingStaysPosted() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        await model.postDay(model.today)
        phone.disk.full = true
        let result = await model.unpostDay(model.today)
        XCTAssertEqual(result, .unsaved)
        XCTAssertTrue(model.isPosted(day: model.today))
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, true)
    }

    func testStoppingSharingWhileThePostIsStillUploading() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        await model.upload()
        let day = model.today
        var stopping: Task<UnpostResult, Never>?
        phone.backend.duringUpsert = {
            phone.backend.duringUpsert = nil
            stopping = Task { await model.unpostDay(day) }
            while model.isPosted(day: day) { await Task.yield() }
        }
        await model.postDay(day)
        let result = await stopping?.value
        XCTAssertEqual(result, .done)
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?[id]?.posted, false)
    }

    func testReportingARecapHidesEveryEntryAndCanBeRetried() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let bob = Profile(id: UserID(raw: "bob"), name: "Bob")
        let ids = ["b1", "b2"].map { IOIID(raw: $0) }
        phone.backend.friendList = [bob]
        phone.backend.feedList = ids.map {
            FeedItem(owner: bob.id, entry: SharedIOI(id: $0, occurredAt: phone.device.time, loggedAt: phone.device.time,
                                                     utcOffset: 0, approached: false, posted: true))
        }
        await model.refreshSocial()
        XCTAssertEqual(model.feed.first?.entries.count, 2)
        phone.backend.unreachable = [ids[1]]
        do {
            try await model.report(bob.id, entries: ids, reason: .spam)
            XCTFail("the second report must fail")
        } catch {}
        XCTAssertEqual(model.feed.first?.entries.map(\.id), [ids[1]])
        phone.backend.unreachable = []
        // The server leaves reported entries out of the feed.
        phone.backend.feedList = []
        try await model.report(bob.id, entries: ids, reason: .spam)
        XCTAssertTrue(model.feed.isEmpty)
        XCTAssertEqual(phone.backend.sent.filter { $0 == "report bob b2 spam" }.count, 2)
    }

    // A8: IOI 1, approach 3, ties share a rank.
    func testLeaderboard() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        func stat(_ name: String, _ iois: Int, _ approaches: Int) -> FriendStats {
            FriendStats(user: Profile(id: UserID(raw: name), name: name), iois: iois, approaches: approaches)
        }
        phone.backend.statList = [stat("Zoe", 0, 0), stat("alice", 1, 1), stat("dan", 4, 0), stat("Bo", 1, 1)]
        await model.refreshSocial()
        XCTAssertEqual(model.week.map(\.user.name), ["alice", "Bo", "dan", "Zoe"])
        XCTAssertEqual(model.week.map(\.points), [4, 4, 4, 0])
        XCTAssertEqual(model.week.map(\.rank), [1, 1, 3, nil])
        XCTAssertEqual(model.week.map(\.isMe), [true, false, false, false])
        // Monday 2026-12-21 is day 20808.
        XCTAssertTrue(phone.backend.sent.contains("stats 20808 20814"))
        XCTAssertTrue(phone.backend.sent.contains("stats 0 20812"))
        // Offline the cache stays; next week it is no longer "this week".
        phone.backend.offline = true
        await model.refreshSocial()
        XCTAssertEqual(model.allTime.count, 4)
        phone.device.time += 7 * 86400
        XCTAssertTrue(model.week.isEmpty)
    }

    func testACardTickShowsOnlyOnceTheServerHasIt() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let sam = UserID(raw: "sam")
        phone.backend.friendList = [Profile(id: sam, name: "Sam")]
        await model.refreshSocial()
        let card = try XCTUnwrap(model.card(with: sam))
        XCTAssertEqual(card.week, 20808)
        XCTAssertFalse(card.mine || card.both)

        phone.backend.offline = true
        do {
            try await model.tickCard(with: sam, card, done: true)
            XCTFail("saved without a server")
        } catch {}
        XCTAssertEqual(model.card(with: sam)?.mine, false)

        phone.backend.offline = false
        try await model.tickCard(with: sam, card, done: true)
        XCTAssertTrue(phone.backend.sent.contains("tick sam 20808"))
        // What the server now answers, as when Sam had ticked first.
        phone.backend.tickList = ["alice", "sam"].map {
            CardTick(friend: sam, week: 20808, from: UserID(raw: $0), card: card.number)
        }
        await model.refreshSocial()
        XCTAssertEqual(model.card(with: sam)?.both, true)
        // Kept for showing offline, and gone with the friendship.
        let again = await phone.launch()
        XCTAssertEqual(again.card(with: sam)?.both, true)
        phone.backend.tickList = []
        phone.backend.offline = false
        phone.backend.failing = ["cardTicks"]
        try await again.removeFriend(sam)
        XCTAssertEqual(again.card(with: sam)?.mine, false)
        // Next week is a new card.
        phone.device.time += 7 * 86400
        let next = try XCTUnwrap(again.card(with: sam))
        XCTAssertTrue(next.number != card.number)
        // Held by age: no card, and nothing is sent.
        await again.systemAnswered(.under14)
        XCTAssertNil(again.card(with: sam))
        let sent = phone.backend.sent.filter { $0.hasPrefix("tick ") }.count
        do {
            try await again.tickCard(with: sam, next, done: true)
            XCTFail("ticked while held")
        } catch {}
        XCTAssertEqual(phone.backend.sent.filter { $0.hasPrefix("tick ") }.count, sent)
    }

    func testAnotherAccountSeesAndUploadsNothing() async throws {
        let phone = Phone()
        let model = await phone.launch()
        let early = logged(model.log())
        try await phone.signIn(model)
        XCTAssertEqual(phone.backend.upserts.map(\.0.raw), ["alice"])
        model.answer(early, approached: .yes)
        model.setContact(early, .number, "5550100200")
        await model.upload()
        phone.backend.offline = true
        phone.device.time += 100
        _ = logged(model.log())
        await model.upload()
        phone.backend.offline = false
        try await model.signOut()
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertNil(model.contact(early))
        XCTAssertEqual(model.log(), .unavailable)
        // The watch keeps logging while signed out: kept for alice.
        phone.device.time += 100
        model.receive(try phone.watchEntry("later", at: phone.device.time))
        let count = phone.backend.upserts.count
        try await phone.signIn(model, "carol")
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertNil(model.contact(early))
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertEqual(phone.backend.upserts.count, count)
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.count, 3)
        XCTAssertEqual(model.contact(early)?.value, "5550100200")
        XCTAssertTrue(phone.backend.upserts.allSatisfy { $0.0.raw == "alice" })
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 3)
    }

    func testAnUploadThatWorksEndsOffline() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.offline = true
        _ = logged(model.log())
        await model.upload()
        XCTAssertTrue(model.sync.offline)
        phone.backend.offline = false
        await model.upload()
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertFalse(model.sync.offline)
    }

    // The watch delivers after another account has signed in.
    func testLateWatchEntryStaysWithItsOwnAccount() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        phone.device.time += 100
        let made = phone.device.time
        phone.device.time += 100
        try await model.signOut()
        try await phone.signIn(model, "carol")
        model = await phone.launch()
        let notified = phone.device.notified
        let count = phone.backend.upserts.count
        model.receive(try phone.watchEntry("late", at: made))
        await model.upload()
        XCTAssertEqual(phone.device.confirmed, ["late"])
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertEqual(phone.device.notified, notified)
        XCTAssertEqual(phone.backend.upserts.count, count)
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.map(\.id.raw), ["late"])
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 1)
        XCTAssertNil(phone.backend.server[UserID(raw: "carol")])
    }

    func testReinstallRestoresEntries() async throws {
        var phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        await model.upload()
        let fresh = Phone()
        fresh.backend.server = phone.backend.server
        fresh.backend.profiles = phone.backend.profiles
        fresh.backend.offline = false
        phone = fresh
        model = await phone.launch()
        phone.backend.failing = ["myEntries"]
        try await phone.signIn(model)
        XCTAssertTrue(model.checkingEarlier, "an empty list is not yet the answer")
        phone.backend.failing = []
        await model.upload()
        XCTAssertFalse(model.checkingEarlier)
        XCTAssertEqual(model.entries.map(\.id), [id])
        XCTAssertEqual(model.entries.first?.approached, .yes)
        model.delete(id)
        await model.upload()
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 0)
    }

    func testOfflineEditThenDeleteSendsOnlyTheDelete() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.offline = true
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.delete(id)
        await model.upload()
        XCTAssertEqual(model.sync.pending, 1)
        XCTAssertEqual(model.sync.waiting, [id])
        XCTAssertTrue(model.sync.offline)
        phone.backend.offline = false
        await model.upload()
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertTrue(phone.backend.upserts.isEmpty)
        XCTAssertEqual(phone.backend.deletes, [id])
    }

    func testRefusedEntryDoesNotBlockTheRest() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.offline = true
        let first = logged(model.log())
        phone.device.time += 100
        let second = logged(model.log())
        await model.upload()
        phone.backend.rejected = [first]
        phone.backend.offline = false
        await model.upload()
        XCTAssertEqual(phone.backend.upserts.map(\.1.id), [second])
        XCTAssertEqual(model.sync.refused, [first])
        XCTAssertEqual(model.sync.pending, 0)
        // Accepted after an edit, it no longer counts as refused.
        phone.backend.rejected = []
        model.answer(first, approached: .yes)
        await model.upload()
        XCTAssertEqual(model.sync.refused, [])
    }

    func testEditDuringUploadIsSentAgain() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.offline = true
        let id = logged(model.log())
        await model.upload()
        phone.backend.offline = false
        let backend = phone.backend
        backend.duringUpsert = {
            backend.duringUpsert = nil
            await MainActor.run { _ = model.answer(id, approached: .yes) }
        }
        await model.upload()
        XCTAssertEqual(backend.upserts.map(\.1.approached), [false, true])
        XCTAssertEqual(model.sync.pending, 0)
    }

    func testDamagedAndLockedFiles() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        await model.upload()

        // Locked is not damaged: nothing is moved or written over.
        let contacts = phone.disk.files["accounts/alice/contacts"]
        phone.disk.locked = ["accounts/alice/contacts"]
        XCTAssertEqual(model.setContact(id, .number, "5550100999"), .unavailable)
        XCTAssertEqual(phone.disk.files["accounts/alice/contacts"], contacts)
        phone.disk.locked = []

        phone.disk.files["accounts/alice/contacts"] = [0xFF]
        model.forgetContacts()
        XCTAssertNil(model.contact(id))
        phone.disk.files["accounts/alice/state"] = [0xFF]
        model = await phone.launch()
        XCTAssertEqual(model.entries.map(\.id), [id])
        let aside = phone.disk.files.filter { $0.key.contains(".damaged-") }
        XCTAssertEqual(aside.count, 2)
        XCTAssertTrue(aside.values.allSatisfy { $0 == [0xFF] })
    }

    func testALostStateFileGetsItsPhotosAndContactsBack() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        model.setSelfie(id, jpeg: [1])
        await model.upload()
        let photo = model.entries.first?.selfieFile
        phone.disk.files["accounts/alice/state"] = []
        model = await phone.launch()
        // The upload after the restore is the one that clears up photos no entry names.
        await model.upload()
        XCTAssertEqual(model.entries.first?.selfieFile, photo)
        XCTAssertEqual(phone.disk.list("accounts/alice/selfies").count, 1)
        XCTAssertEqual(model.entries.first?.gotContact, .yes)
    }

    func testContactsAreReadOnceAndForgotten() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        let path = "accounts/alice/contacts"
        XCTAssertEqual(model.contact(id)?.value, "5550100200")
        phone.disk.locked = [path]
        // Still cached, until the phone may have locked.
        XCTAssertEqual(model.contact(id)?.value, "5550100200")
        model.forgetContacts()
        XCTAssertNil(model.contact(id))
        phone.disk.locked = []
        // A change is seen at once.
        XCTAssertEqual(model.contact(id)?.value, "5550100200")
        model.setContact(id, .number, "5550100999")
        XCTAssertEqual(model.contact(id)?.value, "5550100999")
        // Signing out, another account and deletion leave nothing cached.
        try await model.signOut()
        XCTAssertNil(model.contact(id))
        try await phone.signIn(model, "carol")
        XCTAssertNil(model.contact(id))
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertEqual(model.contact(id)?.value, "5550100999")
        try await model.deleteAccount()
        XCTAssertNil(model.contact(id))
    }

    func testAnswersAreReadOnceAndForgotten() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        XCTAssertTrue(model.guess(id, expected: 4))
        let path = "accounts/alice/awkwardness"
        XCTAssertEqual(model.awkwardness(id)?.expected, 4)
        phone.disk.locked = [path]
        // Still cached, until the phone may have locked.
        XCTAssertEqual(model.awkwardness(id)?.expected, 4)
        model.forgetContacts()
        XCTAssertNil(model.awkwardness(id))
        phone.disk.locked = []
        // A change is seen at once.
        XCTAssertEqual(model.awkwardness(id)?.expected, 4)
        XCTAssertTrue(model.guess(id, expected: 2))
        XCTAssertEqual(model.awkwardness(id)?.expected, 2)
        // Another account and deletion leave nothing cached.
        try await model.signOut()
        try await phone.signIn(model, "carol")
        XCTAssertNil(model.awkwardness(id))
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertEqual(model.awkwardness(id)?.expected, 2)
        try await model.deleteAccount()
        XCTAssertNil(model.awkwardness(id))
    }

    func testDeletingTheAccountDoesNotLiftTheAgeHold() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        await model.systemAnswered(.under14)
        try await model.deleteAccount()
        XCTAssertTrue(model.isAgeHeld)
        XCTAssertEqual(model.log(), .unavailable)
        let again = await phone.launch()
        XCTAssertTrue(again.isAgeHeld)
        // A later answer still lifts it, and a minor stays one until then.
        await again.systemAnswered(.adult)
        XCTAssertFalse(again.isAgeHeld)
    }

    func testNoPromptOutlivesASignOutOrIsMadeWhileSignedOut() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        model.receive(try phone.watchEntry("w1", at: phone.device.time))
        XCTAssertEqual(phone.device.notified.map(\.raw), ["w1"])
        try await model.signOut()
        XCTAssertEqual(phone.device.clearedPrompts, 1)
        phone.device.time += 100
        model.receive(try phone.watchEntry("w2", at: phone.device.time))
        XCTAssertEqual(phone.device.notified.map(\.raw), ["w1"])
        try await phone.signIn(model)
        try await model.deleteAccount()
        XCTAssertTrue(phone.device.clearedPrompts > 1)
    }

    func testACardTickReturnsOnceSavedAndRefreshesBehindIt() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let sam = UserID(raw: "sam")
        phone.backend.friendList = [Profile(id: sam, name: "Sam")]
        await model.refreshSocial()
        let card = try XCTUnwrap(model.card(with: sam))
        let asked = phone.backend.sent.filter { $0 == "feed" }.count
        try await model.tickCard(with: sam, card, done: true)
        XCTAssertEqual(phone.backend.sent.filter { $0 == "feed" }.count, asked)
        XCTAssertEqual(model.card(with: sam)?.mine, true)
    }

    func testAnInviteOpenedAsTheSessionExpiresIsStillOffered() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.user = nil
        model.openInvite("ABCDEFGHJK")
        await model.refresh()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertEqual(model.pendingInvite, "ABCDEFGHJK")
    }

    func testTheWatchLearnsTheDaysCountFromARestore() async throws {
        let phone = Phone()
        let alice = UserID(raw: "alice")
        phone.backend.profiles[alice] = Profile(id: alice, name: "alice")
        let entry = SharedIOI(id: IOIID(raw: "old"), occurredAt: phone.device.time - 60, loggedAt: phone.device.time - 60,
                              utcOffset: 0, approached: false, posted: false)
        phone.backend.server[alice] = [entry.id: entry]
        let model = await phone.launch()
        try await phone.signIn(model)
        XCTAssertEqual(phone.device.watch.last?.count, 1)
    }

    func testDeletingTheAccountWipesAndDropsOlderWatchEntries() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        _ = logged(model.log())
        let old = phone.device.time - 500
        phone.backend.offline = true
        do {
            try await model.deleteAccount()
            XCTFail("offline deletion must fail")
        } catch {}
        XCTAssertEqual(model.entries.count, 1)
        phone.backend.offline = false
        phone.device.time += 100
        try await model.deleteAccount()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertFalse(phone.disk.files.keys.contains { $0.hasPrefix("accounts/") })
        model.receive(try phone.watchEntry("old", at: old))
        XCTAssertTrue(model.entries.isEmpty)
    }

    // Under 14 by way of "I have an account": the sign-in is removed, however long it takes.
    func testUnderAgeSignInIsDeletedFromTheServer() async throws {
        let phone = Phone()
        var model = await phone.launch()
        phone.backend.nextUser = UserID(raw: "kid")
        try await model.verify(email: "kid@example.com", code: "1")
        XCTAssertEqual(model.account, .needsProfile)
        phone.backend.offline = true
        XCTAssertFalse(model.checkBirthDate("2020-01-01"))
        await model.refresh()
        XCTAssertTrue(model.isUnderAgeAccountKept)
        model = await phone.launch()
        XCTAssertTrue(model.isUnderAge)
        XCTAssertTrue(model.isUnderAgeAccountKept)
        XCTAssertNotNil(phone.backend.user)
        phone.backend.offline = false
        model = await phone.launch()
        XCTAssertNil(phone.backend.user)
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertTrue(model.isUnderAge)
        XCTAssertFalse(model.isUnderAgeAccountKept)
    }

    func testAnUnderAgeAnswerNeverDeletesAnAccountWithAProfile() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        try await model.signOut()
        XCTAssertFalse(model.checkBirthDate("2020-01-01"))
        // The session comes back, as if the app had been closed before the profile loaded.
        phone.backend.user = UserID(raw: "alice")
        model = await phone.launch()
        XCTAssertFalse(phone.backend.sent.contains("deleteAccount"))
        XCTAssertFalse(model.isUnderAgeAccountKept)
    }

    func testLostCreateProfileAnswerIsNotARefusal() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await model.verify(email: "alice@example.com", code: "1")
        XCTAssertEqual(phone.device.permissionRequests, 0)
        let alice = Profile(id: UserID(raw: "alice"), name: "alice")
        phone.backend.profiles[alice.id] = alice
        try await model.createProfile(name: "alice", birthDate: "2000-01-01", systemBand: nil)
        XCTAssertEqual(model.account, .ready(alice))
    }

    func testSigningInToAnExistingAccountAsksForNotifications() async throws {
        let phone = Phone()
        let model = await phone.launch()
        phone.backend.profiles[UserID(raw: "alice")] = Profile(id: UserID(raw: "alice"), name: "alice")
        try await model.verify(email: "alice@example.com", code: "1")
        XCTAssertEqual(phone.device.permissionRequests, 1)
    }

    func testFriendsReactionsToMyRecap() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let bob = Profile(id: UserID(raw: "bob"), name: "Bob")
        let me = UserID(raw: "alice")
        phone.backend.friendList = [bob]
        phone.backend.reactionList = [
            RecapReaction(owner: me, day: model.today, from: bob.id, kind: .fire),
            RecapReaction(owner: bob.id, day: model.today, from: me, kind: .clap),
        ]
        await model.refreshSocial()
        XCTAssertEqual(model.reactionsToMe(day: model.today), [ReceivedReaction(from: bob, kind: .fire)])
        XCTAssertTrue(model.reactionsToMe(day: model.today - 1).isEmpty)
    }

    func testAnUndoneOrDeletedEntryLosesItsPrompt() async throws {
        let phone = Phone()
        let model = await phone.launch()
        model.receive(try phone.watchEntry("w1", at: phone.device.time))
        model.receive(try phone.watchEntry("w1", at: phone.device.time, deleted: true))
        XCTAssertEqual(phone.device.unnotified, [IOIID(raw: "w1")])
        phone.device.time += 60
        let id = logged(model.log())
        model.delete(id)
        XCTAssertEqual(phone.device.unnotified, [IOIID(raw: "w1"), id])
    }

    func testSendingACodeSaysWhetherAnAccountMayBeMade() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await model.sendCode(email: "a@example.com", creating: false)
        try await model.sendCode(email: "b@example.com", creating: true)
        XCTAssertEqual(phone.backend.sent.suffix(2), ["sendCode a@example.com false", "sendCode b@example.com true"])
    }

    func testNoNetworkStopsTheUploadAtTheFirstEntry() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.networkDown = true
        for _ in 0..<3 {
            phone.device.time += 60
            _ = logged(model.log())
        }
        await model.upload()
        phone.backend.sent = []
        await model.upload()
        XCTAssertEqual(phone.backend.sent.filter { $0.hasPrefix("upsert") }.count, 1)
        XCTAssertEqual(model.sync.pending, 3)
        XCTAssertTrue(model.sync.offline)
    }

    func testAManyEntryUploadIsSavedByTheEnd() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.offline = true
        for n in 0..<21 {
            _ = logged(model.log(at: phone.device.time - n * 8600))
        }
        await model.upload()
        phone.backend.offline = false
        await model.upload()
        model = await phone.launch()
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertEqual(model.entries.count, 21)
    }

    func testOneFailedRequestKeepsTheOthers() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.friendList = [Profile(id: UserID(raw: "bob"), name: "Bob")]
        phone.backend.failing = ["reactions"]
        await model.refreshSocial()
        XCTAssertEqual(model.friends.map(\.name), ["Bob"])
        XCTAssertTrue(model.sync.offline)
    }

    func testABlockDuringARefreshIsNotUndoneByIt() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let bob = Profile(id: UserID(raw: "bob"), name: "Bob")
        phone.backend.friendList = [bob]
        phone.backend.feedList = [FeedItem(owner: bob.id, entry: SharedIOI(
            id: IOIID(raw: "b1"), occurredAt: phone.device.time, loggedAt: phone.device.time,
            utcOffset: 0, approached: false, posted: true))]
        await model.refreshSocial()
        XCTAssertFalse(model.feed.isEmpty)
        let backend = phone.backend
        backend.duringFeed = {
            backend.friendList = []
            backend.feedList = []
            // Not awaited here: it waits for this very refresh, which must then ask again.
            Task { try? await model.block(bob.id) }
            while !model.friends.isEmpty { await Task.yield() }
        }
        backend.sent = []
        await model.refreshSocial()
        XCTAssertTrue(model.feed.isEmpty)
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertEqual(backend.sent.filter { $0 == "feed" }.count, 2)
    }

    func testReportingAPersonAlsoBlocksAndCanBeRetried() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let bob = UserID(raw: "bob")
        for failing in ["report", "block"] {
            phone.backend.failing = [failing]
            do {
                try await model.report(bob, entries: [], reason: .spam)
                XCTFail("\(failing) must fail")
            } catch {}
        }
        phone.backend.failing = []
        phone.backend.sent = []
        try await model.report(bob, entries: [], reason: .spam)
        XCTAssertEqual(Array(phone.backend.sent.prefix(2)), ["block bob", "report bob  spam"])
        phone.backend.sent = []
        try await model.report(bob, entries: [IOIID(raw: "b1")], reason: .spam)
        XCTAssertFalse(phone.backend.sent.contains("block bob"))
    }

    func testNoCardIsOfferedWithSomeoneReported() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let bob = UserID(raw: "bob")
        XCTAssertNotNil(model.card(with: bob))
        try await model.report(bob, entries: [IOIID(raw: "b1")], reason: .spam)
        XCTAssertNil(model.card(with: bob))
        XCTAssertNotNil(model.card(with: UserID(raw: "carol")))
        let again = await phone.launch()
        XCTAssertNil(again.card(with: bob))
    }

    private func guessedAndRated(_ model: AppModel, _ expected: Int, _ was: Int) -> IOIID {
        let id = logged(model.log())
        XCTAssertTrue(model.guess(id, expected: expected))
        model.answer(id, approached: .yes)
        XCTAssertTrue(model.rate(id, was: was))
        return id
    }

    func testExpectedAgainstActualNeedsEnoughAndStaysOnThePhone() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        var ids: [IOIID] = []
        for (expected, was) in [(4, 2), (5, 5), (3, 4), (4, 3)] {
            ids.append(guessedAndRated(model, expected, was))
            phone.device.time += 60
        }
        XCTAssertNil(model.awkwardnessAverages)
        // A fifth with no rating, and one with no approach, count for nothing.
        let fifth = logged(model.log())
        model.guess(fifth, expected: 2)
        model.answer(fifth, approached: .yes)
        phone.device.time += 60
        let stayed = logged(model.log())
        model.guess(stayed, expected: 5)
        model.answer(stayed, approached: .no)
        XCTAssertFalse(model.rate(stayed, was: 1))
        XCTAssertNil(model.awkwardnessAverages)
        XCTAssertTrue(model.rate(fifth, was: 3))
        // Worse than expected shows as it is: 18 and 17 over 5.
        var average = try XCTUnwrap(model.awkwardnessAverages)
        XCTAssertEqual([average.count, average.expected, average.was], [5, 36, 34])
        model.rate(fifth, was: 5)
        average = try XCTUnwrap(model.awkwardnessAverages)
        XCTAssertEqual([average.expected, average.was], [36, 38])

        await model.postDay(model.today)
        XCTAssertFalse(phone.backend.sent.contains { $0.lowercased().contains("awkward") || $0.contains("expected") })
        XCTAssertEqual(phone.disk.kinds["accounts/alice/awkwardness"], .sealed)
        XCTAssertFalse(String(decoding: phone.disk.files["accounts/alice/state"]!, as: UTF8.self).contains("expected"))
        model = await phone.launch()
        XCTAssertEqual(model.awkwardness(ids[0]), Awkwardness(expected: 4, was: 2))

        // "Not this time" keeps the guess and drops how it was.
        model.answer(ids[0], approached: .no)
        XCTAssertEqual(model.awkwardness(ids[0]), Awkwardness(expected: 4))
        XCTAssertNil(model.awkwardnessAverages)
        model.delete(ids[1])
        XCTAssertNil(model.awkwardness(ids[1]))

        try await model.signOut()
        XCTAssertNil(model.awkwardness(ids[2]))
        try await phone.signIn(model, "carol")
        XCTAssertNil(model.awkwardness(ids[2]))
        try await model.signOut()
        try await phone.signIn(model)
        XCTAssertNotNil(model.awkwardness(ids[2]))
        try await model.deleteAccount()
        XCTAssertFalse(phone.disk.files.keys.contains { $0.contains("awkwardness") })
    }

    func testAGuessIsOnlyTakenBeforehand() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let late = logged(model.log(at: phone.device.time - 3600))
        XCTAssertFalse(model.guess(late, expected: 3))
        let id = logged(model.log())
        XCTAssertFalse(model.guess(id, expected: 6))
        XCTAssertFalse(model.rate(id, was: 3))
        XCTAssertTrue(model.guess(id, expected: 3))
        XCTAssertTrue(model.guess(id, expected: nil))
        XCTAssertNil(model.awkwardness(id))
        model.answer(id, approached: .yes)
        XCTAssertFalse(model.guess(id, expected: 3))
        XCTAssertFalse(model.rate(id, was: 3))
        phone.device.time += 60
        let old = logged(model.log())
        phone.device.time += 601
        XCTAssertFalse(model.guess(old, expected: 3))
    }

    func testAnswersDeletedWhileLockedAreErasedLaterAndOldFilesStillLoad() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        // Files from before there were answers.
        XCTAssertNil(phone.disk.files["accounts/alice/awkwardness"])
        model = await phone.launch()
        XCTAssertEqual(model.entries.map(\.id), [id])
        XCTAssertEqual(model.contact(id)?.value, "5550100200")
        XCTAssertNil(model.awkwardness(id))
        XCTAssertNil(model.awkwardnessAverages)

        phone.device.time += 60
        let other = logged(model.log())
        model.guess(other, expected: 4)
        phone.disk.locked = ["accounts/alice/awkwardness"]
        model.delete(other)
        phone.disk.locked = []
        await model.upload()
        XCTAssertNil(model.awkwardness(other))
    }

    func testDeleteAllContacts() async throws {
        let phone = Phone()
        let model = await phone.launch()
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        XCTAssertNotNil(model.contact(id))
        model.deleteAllContacts()
        XCTAssertNil(model.contact(id))
        XCTAssertEqual(model.entries.count, 1)
    }

    func testANewInstallEndsTheLeftoverSession() async throws {
        let phone = Phone()
        phone.backend.user = UserID(raw: "alice")
        let model = await phone.launch()
        XCTAssertNil(phone.backend.user)
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertFalse(phone.backend.sent.contains("myEntries"))
    }

    func testAnUpgradeOrALockedPhoneStaysSignedIn() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        // An index written before this check existed.
        phone.disk.files["index"] = try phone.coder.encode(PhoneIndex(last: UserID(raw: "alice"), signedIn: true))
        model = await phone.launch()
        XCTAssertNotNil(phone.backend.user)
        phone.disk.locked = ["index"]
        model = await phone.launch()
        XCTAssertNotNil(phone.backend.user)
        // A damaged index beside an account's data is not a new install.
        phone.disk.locked = []
        phone.disk.files["index"] = [0xFF]
        model = await phone.launch()
        XCTAssertNotNil(phone.backend.user)
    }

    func testDeletionWithALostAnswerIsFinishedLater() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        await model.upload()

        // Never reached the server: a relaunch erases nothing.
        phone.backend.offline = true
        try? await model.deleteAccount()
        phone.backend.offline = false
        model = await phone.launch()
        XCTAssertEqual(model.contact(id)?.value, "5550100200")
        XCTAssertNotNil(phone.backend.user)

        phone.backend.deletionAnswerLost = true
        try? await model.deleteAccount()
        XCTAssertEqual(model.entries.count, 1)
        phone.backend.deletionAnswerLost = false
        model = await phone.launch()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertNil(phone.backend.user)
        XCTAssertFalse(phone.disk.files.keys.contains { $0.hasPrefix("accounts/") })
    }

    func testAnEraseCutShortIsFinishedAtLaunch() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        _ = logged(model.log())
        // Killed after the server confirmed, before anything was erased.
        phone.disk.files["index"] = try phone.coder.encode(
            PhoneIndex(last: UserID(raw: "alice"), signedIn: true, deleted: true))
        model = await phone.launch()
        XCTAssertFalse(phone.disk.files.keys.contains { $0.hasPrefix("accounts/") })
        XCTAssertNil(phone.backend.user)
        XCTAssertEqual(model.account, .signedOut)
    }

    /// Alice with a contact, a selfie and one log the server doesn't have, whose deletion ends unanswered.
    private func abandonedDeletion(_ phone: Phone, reachedServer: Bool) async throws {
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        model.setSelfie(id, jpeg: [1])
        await model.upload()
        phone.device.time += 100
        phone.backend.failing = ["upsert"]
        _ = logged(model.log())
        await model.upload()
        phone.backend.deletionAnswerLost = reachedServer
        phone.backend.offline = !reachedServer
        try? await model.deleteAccount()
        phone.backend.deletionAnswerLost = false
        phone.backend.offline = false
        phone.backend.failing = []
        phone.device.time += 100
    }

    private func accountFiles(_ phone: Phone, _ name: String = "alice") -> Int {
        phone.disk.files.keys.filter { $0.hasPrefix("accounts/\(name)/") }.count
    }

    private func deletions(_ phone: Phone) -> Int { phone.backend.sent.filter { $0 == "deleteAccount" }.count }

    func testComingBackToTheAppDuringADeletionDoesNotAskForAName() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        var shown: AccountStatus?
        phone.backend.duringDelete = {
            await model.refresh()
            shown = model.account
        }
        try await model.deleteAccount()
        XCTAssertEqual(shown, .ready(Profile(id: UserID(raw: "alice"), name: "alice")))
        XCTAssertEqual(model.account, .signedOut)
    }

    func testAnAbandonedDeletionIsErasedOnlyOnceTheSessionIsGone() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: true)
        // Offline with the session still there: nothing is touched.
        phone.backend.networkDown = true
        var model = await phone.launch()
        XCTAssertEqual(model.entries.count, 2)
        XCTAssertFalse(model.deletionUnconfirmed)
        // The session expires.
        phone.backend.user = nil
        await model.refresh()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertTrue(model.deletionUnconfirmed)
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(accountFiles(phone), 0)
        model = await phone.launch()
        XCTAssertTrue(model.deletionUnconfirmed)
        XCTAssertEqual(deletions(phone), 1)
    }

    func testSigningInAgainOffersToFinishAndNeverDoesItAlone() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: false)
        phone.backend.user = nil
        var model = await phone.launch()
        XCTAssertTrue(model.deletionUnconfirmed)
        try await phone.signIn(model)
        model = await phone.launch()
        XCTAssertTrue(model.deletionUnfinished)
        XCTAssertFalse(model.deletionUnconfirmed)
        XCTAssertEqual(model.entries.count, 1)
        XCTAssertEqual(deletions(phone), 1)
        try await model.deleteAccount()
        XCTAssertFalse(model.deletionUnconfirmed)
        XCTAssertFalse(model.deletionUnfinished)
        XCTAssertNil(phone.backend.profiles[UserID(raw: "alice")])
        model = await phone.launch()
        XCTAssertFalse(model.deletionUnconfirmed)
    }

    func testTheNoteCanBeDismissed() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: false)
        phone.backend.user = nil
        var model = await phone.launch()
        model.dismissDeletionNote()
        model = await phone.launch()
        XCTAssertFalse(model.deletionUnconfirmed)
    }

    func testADeletionThatFailedInPlainSightErasesNothingLater() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: false)
        // The server answers with the profile: they are still using the account.
        var model = await phone.launch()
        phone.backend.failing = ["upsert"]
        _ = logged(model.log())
        try await model.signOut()
        model = await phone.launch()
        XCTAssertFalse(model.deletionUnconfirmed)
        XCTAssertGreaterThan(accountFiles(phone), 0)
    }

    func testKeepingTheAccountAfterAFailedDeletionErasesNothing() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        model.answer(id, approached: .yes)
        model.setContact(id, .number, "5550100200")
        phone.backend.offline = true
        try? await model.deleteAccount()
        let before = accountFiles(phone)
        XCTAssertGreaterThan(before, 0)
        model.dismissDeletionNote()
        phone.backend.offline = false
        try await model.signOut()
        XCTAssertEqual(accountFiles(phone), before)
        XCTAssertFalse(model.deletionUnconfirmed)
    }

    func testSigningOutWithADeletionPendingErases() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: false)
        phone.backend.networkDown = true
        let model = await phone.launch()
        phone.backend.networkDown = false
        try await model.signOut()
        XCTAssertTrue(model.deletionUnconfirmed)
        XCTAssertEqual(accountFiles(phone), 0)
    }

    func testALockedPhoneErasesNothingUntilItCanBeRead() async throws {
        let phone = Phone()
        try await abandonedDeletion(phone, reachedServer: true)
        phone.backend.user = nil
        phone.disk.locked = ["index", "accounts/alice/state", "accounts/alice/contacts"]
        let model = await phone.launch()
        XCTAssertGreaterThan(accountFiles(phone), 0)
        phone.disk.locked = ["accounts/alice/state", "accounts/alice/contacts"]
        await model.refresh()
        XCTAssertEqual(accountFiles(phone), 0)
        XCTAssertTrue(model.deletionUnconfirmed)
    }

    func testAnUnconfirmedEraseCutShortIsFinishedAtLaunch() async throws {
        let alice = UserID(raw: "alice")
        // Killed before erasing, or (an older build) after signing out without erasing.
        for saved in [PhoneIndex(last: alice, signedIn: true, deleting: alice, deleted: true, unconfirmed: alice),
                      PhoneIndex(last: alice, signedIn: false, deleting: alice)] {
            let phone = Phone()
            try await abandonedDeletion(phone, reachedServer: true)
            phone.backend.user = nil
            phone.disk.files["index"] = try phone.coder.encode(saved)
            let model = await phone.launch()
            XCTAssertEqual(accountFiles(phone), 0)
            XCTAssertTrue(model.deletionUnconfirmed)
        }
    }

    func testADifferentAccountSigningInLeavesTheNoteAndKeepsItsOwnData() async throws {
        // With or without the app having noticed first that the session is gone.
        for noticed in [true, false] {
            let phone = Phone()
            try await abandonedDeletion(phone, reachedServer: true)
            phone.backend.networkDown = true
            var model = await phone.launch()
            phone.backend.networkDown = false
            phone.backend.user = nil
            if noticed { await model.refresh() }
            try await phone.signIn(model, "bob")
            XCTAssertEqual(accountFiles(phone), 0)
            XCTAssertFalse(model.deletionUnfinished)
            _ = logged(model.log())
            await model.upload()
            model = await phone.launch()
            XCTAssertEqual(model.account, .ready(Profile(id: UserID(raw: "bob"), name: "bob")))
            XCTAssertEqual(model.entries.count, 1)
            try await model.deleteAccount()
            XCTAssertTrue(model.deletionUnconfirmed)
        }
    }

    func testWatchEntriesAroundAnUnconfirmedErase() async throws {
        let phone = Phone()
        // Carol used the phone first; one of carol's watch entries is still on its way.
        let first = await phone.launch()
        try await phone.signIn(first, "carol")
        let carols = phone.device.time
        try await first.signOut()
        phone.device.time += 3600
        try await abandonedDeletion(phone, reachedServer: true)
        phone.backend.networkDown = true
        let model = await phone.launch()
        model.receive(try phone.watchEntry("before", at: phone.device.time))
        let late = phone.device.time + 40
        phone.device.time += 80
        phone.backend.user = nil
        await model.refresh()
        phone.backend.networkDown = false
        XCTAssertEqual(accountFiles(phone), 0)
        // Logged before the erase, delivered after: gone with the account, but confirmed to the watch.
        model.receive(try phone.watchEntry("late", at: late))
        XCTAssertTrue(model.entries.isEmpty)
        XCTAssertEqual(phone.device.confirmed.last, "late")
        model.receive(try phone.watchEntry("carols", at: carols))
        model.receive(try phone.watchEntry("after", at: phone.device.time))
        XCTAssertEqual(model.entries.map(\.id.raw), ["after"])
        try await phone.signIn(model)
        model.receive(try phone.watchEntry("later", at: late - 1))
        XCTAssertFalse(model.entries.contains { $0.id.raw == "later" })
        try await model.signOut()
        try await phone.signIn(model, "carol")
        XCTAssertEqual(model.entries.map(\.id.raw), ["carols"])
    }

    func testSignedOutShowsWhileTheLeftoverSessionIsStillBeingEnded() async throws {
        let phone = Phone()
        phone.backend.user = UserID(raw: "alice")
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        phone.backend.duringSignOut = { for await _ in held { break } }
        let model = AppModel(backend: phone.backend, disk: phone.disk, coder: phone.coder, device: phone.device,
                             newInstallSignsOut: true)
        let launch = Task { await model.start() }
        while !phone.backend.sent.contains("signOut") { await Task.yield() }
        XCTAssertEqual(model.account, .signedOut)
        // A return to the foreground doesn't restore it either.
        let again = Task { await model.refresh() }
        let signing = Task { try await phone.signIn(model, "bob") }
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertFalse(phone.backend.sent.contains { $0.hasPrefix("verify") })
        release.yield()
        try await signing.value
        await launch.value
        await again.value
        XCTAssertEqual(phone.backend.user, UserID(raw: "bob"))
        XCTAssertEqual(model.account, .ready(Profile(id: UserID(raw: "bob"), name: "bob")))
    }

    func testALeftoverSessionThatCannotBeEndedIsNeverRestored() async throws {
        let phone = Phone()
        phone.backend.user = UserID(raw: "alice")
        phone.backend.offline = true
        var model = await phone.launch()
        XCTAssertEqual(model.account, .signedOut)
        model = await phone.launch()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertFalse(phone.backend.sent.contains("myProfile"))
    }

    func testAnUploadWithNothingToSendLeavesTheOfflineStateAlone() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.networkDown = true
        await model.refresh()
        XCTAssertTrue(model.sync.offline)
        await model.upload()
        XCTAssertTrue(model.sync.offline)
        phone.backend.networkDown = false
        await model.refresh()
        XCTAssertFalse(model.sync.offline)
    }

    func testLastWeekIsOfferedOnlyWithSomethingInIt() async throws {
        let phone = Phone()
        // The clock is Thursday 24 Dec 12:00, so last week runs Mon 14 04:00 to Mon 21 04:00.
        let monday = phone.device.time - 10 * 86400 - 8 * 3600
        let model = await phone.launch()
        try await phone.signIn(model)
        let sam = Profile(id: UserID(raw: "sam"), name: "Sam")
        func friend(_ daysFromMonday: Int) -> [FriendRecap] {
            let day = dayNumber(at: monday, utcOffset: 0) + daysFromMonday
            return [FriendRecap(owner: sam, day: day, entries: [], reactions: [], mine: nil)]
        }
        XCTAssertFalse(model.hasLastWeek(feed: []))
        XCTAssertTrue(model.hasLastWeek(feed: friend(0)))
        XCTAssertTrue(model.hasLastWeek(feed: friend(6)))
        XCTAssertFalse(model.hasLastWeek(feed: friend(-1)))
        XCTAssertFalse(model.hasLastWeek(feed: friend(7)))
        for (id, at) in [("before", monday - 3600), ("after", monday + 7 * 86400)] {
            model.receive(try phone.watchEntry(id, at: at))
        }
        XCTAssertFalse(model.hasLastWeek(feed: []))
        model.receive(try phone.watchEntry("first", at: monday))
        XCTAssertTrue(model.hasLastWeek(feed: []))
        try await model.signOut()
        XCTAssertFalse(model.hasLastWeek(feed: friend(0)))
    }

    func testLimitsAndAge() async throws {
        let phone = Phone()
        let model = await phone.launch()
        XCTAssertEqual(model.log(at: phone.device.time + 1), .outOfRange)
        XCTAssertEqual(model.log(at: phone.device.time - editWindow - 1), .outOfRange)
        _ = logged(model.log())
        XCTAssertEqual(model.log(), .tooSoon)
        for _ in 1..<10 {
            phone.device.time += 60
            _ = logged(model.log())
        }
        phone.device.time += 60
        XCTAssertEqual(model.log(), .dayFull)
        XCTAssertFalse(model.checkBirthDate("soon"))
        XCTAssertFalse(model.isUnderAge)
        // 14 on the day itself; a day short is 13.
        XCTAssertTrue(model.checkBirthDate("2012-12-24"))
        XCTAssertFalse(model.checkBirthDate("2012-12-25"))
        XCTAssertTrue(model.isUnderAge)
        let again = await phone.launch()
        XCTAssertFalse(again.checkBirthDate("2000-01-01"))
    }

    func testASessionTheServerEndedShowsSignedOutAndKeepsEntries() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.networkDown = true
        let id = logged(model.log())
        phone.backend.networkDown = false
        phone.backend.revoked = true
        await model.refresh()
        XCTAssertEqual(model.account, .signedOut)
        XCTAssertFalse(model.sync.offline)
        phone.backend.revoked = false
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.map(\.id), [id])
    }

    func testSigningOutOthersFromASignedOutDeviceSignsThisOneOut() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        phone.backend.revoked = true
        do {
            try await model.signOutOthers()
            XCTFail("the other devices were not signed out")
        } catch {}
        XCTAssertEqual(model.account, .signedOut)
        phone.backend.revoked = false
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.map(\.id), [id])
    }

    func testALaunchWhileTheFilesAreLockedTellsTheWatchNothing() async throws {
        let phone = Phone()
        var model = await phone.launch()
        XCTAssertEqual(phone.device.watch.last?.count, 0, "a new install still says where it is")
        try await phone.signIn(model)
        _ = logged(model.log())
        phone.disk.locked = ["index", "accounts/alice/state"]
        phone.device.watch = []
        model = await phone.launch()
        model.tellWatch()
        XCTAssertTrue(phone.device.watch.isEmpty)
        phone.disk.locked = []
        await model.refresh()
        XCTAssertEqual(phone.device.watch.last?.count, 1)
        try await model.signOut()
        XCTAssertEqual(phone.device.watch.last?.count, 0)
    }

    // MARK: - Years of data

    /// `days` days of ten entries, the last one ending an hour before now, as another phone left them.
    private func history(_ phone: Phone, days: Int) -> [IOIID: SharedIOI] {
        var all: [IOIID: SharedIOI] = [:]
        for day in 0..<days {
            for n in 0..<10 {
                let at = phone.device.time - 3600 - day * 86400 - n * 60
                let id = IOIID(raw: "h\(day)-\(n)")
                all[id] = SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: 0, approached: n == 0, posted: false)
            }
        }
        return all
    }

    func testTwoYearsOfEntriesStayInStepWithEveryChange() async throws {
        let phone = Phone()
        phone.backend.server[UserID(raw: "alice")] = history(phone, days: 730)
        let model = await phone.launch()
        try await phone.signIn(model)
        XCTAssertEqual(model.entries.count, 7300)
        XCTAssertTrue(zip(model.entries, model.entries.dropFirst()).allSatisfy { $0.occurredAt > $1.occurredAt })
        XCTAssertEqual(model.todayEntries.count, 10)
        // The list is kept between reads; each kind of change must show in the next one.
        model.delete(IOIID(raw: "h0-0"))
        XCTAssertEqual(model.entries.count, 7299)
        XCTAssertEqual(model.entries.first?.id.raw, "h0-1")
        XCTAssertTrue(model.answer(IOIID(raw: "h0-1"), approached: .no))
        XCTAssertEqual(model.entries.first?.approached, .no)
        let id = logged(model.log())
        XCTAssertEqual(model.entries.first?.id, id)
        XCTAssertEqual(model.todayEntries.count, 10)
        // Past 04:00, and then in a zone where it is not yet.
        phone.device.time += 16 * 3600
        XCTAssertTrue(model.todayEntries.isEmpty)
        phone.device.offset = -5 * 3600
        XCTAssertEqual(model.todayEntries.count, 10)
        try await model.signOut()
        XCTAssertTrue(model.entries.isEmpty)
        try await phone.signIn(model, "carol")
        XCTAssertTrue(model.entries.isEmpty)
    }

    func testMonthsOfflineUploadEachEntryOnce() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.networkDown = true
        for _ in 0..<90 {
            phone.device.time += 86400
            for _ in 0..<3 {
                phone.device.time += 60
                _ = logged(model.log())
            }
        }
        await model.upload()
        model = await phone.launch()
        XCTAssertEqual(model.sync.pending, 270)
        phone.backend.networkDown = false
        await model.refresh()
        await model.upload()
        XCTAssertEqual(model.sync.pending, 0)
        XCTAssertEqual(phone.backend.server[UserID(raw: "alice")]?.count, 270)
        XCTAssertEqual(phone.backend.upserts.count, 270)
    }

    // Only the last 100 are confirmed at once; the watch sends the rest again.
    func testALongQueueFromTheWatchIsConfirmedInTheEnd() async throws {
        let phone = Phone()
        let model = await phone.launch()
        var waiting: [String: [UInt8]] = [:]
        for n in 0..<250 {
            waiting["w\(n)"] = try phone.watchEntry("w\(n)", at: phone.device.time - n * 9000)
        }
        phone.device.time += 1
        for _ in 0..<3 {
            for bytes in waiting.values { model.receive(bytes) }
            for key in phone.device.confirmed { waiting[key] = nil }
        }
        XCTAssertTrue(waiting.isEmpty)
        XCTAssertEqual(model.entries.count, 250)
    }

    func testFriendsWithOneNameKeepOneOrderInTheFeed() async throws {
        let phone = Phone()
        let ids = (10..<22).map { UserID(raw: "friend-\($0)") }
        phone.backend.friendList = ids.map { Profile(id: $0, name: "Sam") }
        phone.backend.feedList = ids.map {
            FeedItem(owner: $0, entry: SharedIOI(id: IOIID(raw: "of-\($0.raw)"), occurredAt: phone.device.time,
                                                 loggedAt: phone.device.time, utcOffset: 0, approached: false, posted: true))
        }
        let model = await phone.launch()
        try await phone.signIn(model)
        await model.refreshSocial()
        XCTAssertEqual(model.feed.map(\.owner.id), ids)
    }

    func testFriendsDataIsSavedApartFromTheLog() async throws {
        let phone = Phone()
        var model = await phone.launch()
        try await phone.signIn(model)
        let bob = Profile(id: UserID(raw: "bob"), name: "Bob")
        phone.backend.friendList = [bob]
        phone.backend.statList = [FriendStats(user: bob, iois: 1, approaches: 1)]
        await model.refreshSocial()
        let social = phone.disk.files["accounts/alice/social"]
        XCTAssertNotNil(social)
        _ = logged(model.log())
        await model.upload()
        XCTAssertEqual(phone.disk.files["accounts/alice/social"], social)
        phone.backend.networkDown = true
        model = await phone.launch()
        XCTAssertEqual(model.friends, [bob])
        XCTAssertEqual(model.allTime.first?.approaches, 1)
        // Blocked while nothing can be saved: the old copy must not bring them back.
        phone.backend.networkDown = false
        phone.backend.friendList = []
        phone.backend.statList = []
        phone.disk.full = true
        try await model.block(bob.id)
        phone.disk.full = false
        phone.backend.networkDown = true
        model = await phone.launch()
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertTrue(model.allTime.isEmpty)
    }

    // MARK: - The system's age range, asked after sign-up

    func testAnUnderFourteenAnswerHoldsThePhoneKeepsEntriesAndALaterAnswerLiftsIt() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        await model.upload()
        phone.backend.ageAgrees = false
        await model.systemAnswered(.under14)
        XCTAssertTrue(model.isAgeHeld)
        XCTAssertTrue(model.isAgeDisputed)
        XCTAssertFalse(model.isUnderAge, "not the permanent refusal of a typed birth date")
        XCTAssertTrue(phone.backend.sent.contains("reportAgeBand under14"))
        // Still held after a relaunch with no connection, and nothing is gone.
        phone.backend.networkDown = true
        let again = await phone.launch()
        XCTAssertTrue(again.isAgeHeld)
        XCTAssertEqual(again.entries.map(\.id), [id])
        phone.backend.networkDown = false
        phone.backend.ageAgrees = true
        await again.systemAnswered(.adult)
        XCTAssertFalse(again.isAgeHeld)
        XCTAssertFalse(again.isAgeDisputed)
        XCTAssertEqual(again.entries.map(\.id), [id])
        XCTAssertEqual(phone.backend.user, UserID(raw: "alice"))
        XCTAssertFalse(phone.backend.sent.contains("deleteAccount"))
    }

    func testAHeldPhoneLogsAndSendsNothingUntilItIsLifted() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        let id = logged(model.log())
        XCTAssertNotNil(phone.device.widget)
        await model.systemAnswered(.under14)
        XCTAssertNil(phone.device.widget, "the widget shows nothing")
        XCTAssertTrue(phone.device.unnotified.contains(id), "no reminder about an entry they can't open")
        XCTAssertEqual(model.log(), .unavailable)
        // One from the watch is kept, but not sent or announced.
        phone.device.time += 3600
        let watch = try phone.watchEntry("w1", at: phone.device.time)
        let before = phone.backend.sent
        model.receive(watch)
        await model.upload()
        XCTAssertEqual(model.entries.count, 2)
        XCTAssertEqual(phone.backend.sent, before)
        XCTAssertFalse(phone.device.notified.contains(IOIID(raw: "w1")))
        await model.systemAnswered(.adult)
        await model.upload()
        XCTAssertNotNil(phone.device.widget)
        XCTAssertEqual(model.sync.pending, 0)
    }

    func testANewPhoneLearnsOfADisagreementFromTheServer() async throws {
        let phone = Phone()
        let model = await phone.launch()
        phone.backend.disputed = [UserID(raw: "alice")]
        try await phone.signIn(model)
        await model.refresh()
        XCTAssertTrue(model.isAgeDisputed)
        phone.backend.disputed = []
        await model.refresh()
        XCTAssertFalse(model.isAgeDisputed)
    }

    func testAnUnderFourteenAnswerHoldsEvenWhenTheServerCannotBeTold() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.networkDown = true
        await model.systemAnswered(.under14)
        XCTAssertTrue(model.isAgeHeld)
    }

    func testADisagreementIsKeptUntilAnAnswerThatAgrees() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        phone.backend.ageAgrees = false
        await model.systemAnswered(.teen)
        XCTAssertTrue(model.isAgeDisputed)
        XCTAssertFalse(model.isAgeHeld, "logging stays open")
        _ = logged(model.log())
        // An answer that can't be sent changes nothing.
        phone.backend.networkDown = true
        await model.systemAnswered(.adult)
        let again = await phone.launch()
        XCTAssertTrue(again.isAgeDisputed)
        phone.backend.networkDown = false
        phone.backend.ageAgrees = true
        await again.systemAnswered(.adult)
        XCTAssertFalse(again.isAgeDisputed)
    }

    func testAnAccountWithNoAnswerAndAnotherAccountAreNotDisputed() async throws {
        let phone = Phone()
        let model = await phone.launch()
        try await phone.signIn(model)
        XCTAssertFalse(model.isAgeDisputed)
        XCTAssertFalse(phone.backend.sent.contains { $0.hasPrefix("reportAgeBand") })
        phone.backend.ageAgrees = false
        await model.systemAnswered(.teen)
        try await model.signOut()
        try await phone.signIn(model, "carol")
        XCTAssertFalse(model.isAgeDisputed)
    }
}

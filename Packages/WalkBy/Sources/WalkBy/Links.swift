import Foundation

struct Link {
    let id: LinkID
    let maxPacket: Int
    let opened: Date
    /// When a check last began on this link, or when it opened.
    var active: Date
    let key: PrivateKey
    var buffer = Data()
    var channel: Channel?
    var rssi: [Int] = []  // last three
    var rssiAt = Date.distantPast
    var round: Round?
    /// Central only: nil until the first round.
    var nextRound: Date?
    /// Set once a check on this link said yes on both sides.
    var match: LinkMatch?
}

/// One "did we both press?" check in flight.
struct Round {
    let started: Date
    /// The press this round said yes with, nil if it said no.
    let said: Press?
    /// Central only, until ANSWER arrives.
    var secret: PrivateKey?
    var z: Data?
    /// Our half of the sign, hidden from the peer until it can no longer change its answer.
    let half: Data
    /// What the peer's half must hash to.
    var peerHalfHash: Data?
    /// Peripheral only: the central's commitment to its z.
    var peerCommit: Data?
}

struct LinkMatch {
    let press: Press
    let z: Data
    let half: Data
    let peerHalfHash: Data
    var confirmed = false
}

extension Engine {
    private func index(_ id: LinkID) -> Int? {
        links.firstIndex { $0.id == id }
    }

    private mutating func drop(_ id: LinkID, retryAfter: TimeInterval) {
        effects.append(.close(id, retryAfter: retryAfter))
        links.removeAll { $0.id == id }
    }

    mutating func openLink(_ id: LinkID, maxPacket: Int, at now: Date) {
        links.removeAll { $0.id == id }
        // Far or silent phones must not keep every place. The wait is longer than a central's own pause
        // after a match.
        if links.count >= tuning.maxLinks {
            let quiet = links.filter {
                $0.round == nil && now.timeIntervalSince($0.active) >= tuning.pressWindow + tuning.roundTimeout
            }
            if let idle = quiet.min(by: { $0.active < $1.active }) { drop(idle.id, retryAfter: tuning.reconnectDelay) }
        }
        guard links.count < tuning.maxLinks, let key = try? privateKey() else {
            return drop(id, retryAfter: tuning.reconnectDelay)
        }
        links.append(Link(id: id, maxPacket: max(2, maxPacket), opened: now, active: now, key: key))
        if id.isCentral { write(hello(key), on: links.count - 1) }
    }

    mutating func noteRSSI(_ dbm: Int, on id: LinkID, at now: Date) {
        // CoreBluetooth reports 127 when it has no reading.
        guard dbm < 0, let i = index(id) else { return }
        links[i].rssi = Array((links[i].rssi + [dbm]).suffix(3))
        links[i].rssiAt = now
    }

    /// Time out stuck links, then start the rounds that are due.
    mutating func pump(at now: Date) {
        let stuck = links.filter { link in
            if link.channel == nil { return now.timeIntervalSince(link.opened) >= tuning.helloTimeout }
            guard let round = link.round else { return false }
            return now.timeIntervalSince(round.started) >= tuning.roundTimeout
        }
        for link in stuck { drop(link.id, retryAfter: tuning.reconnectDelay) }

        for i in links.indices where links[i].id.isCentral && links[i].channel != nil {
            if let due = links[i].nextRound {
                // A due time further off than any we set means the clock was moved back.
                if now < due, due.timeIntervalSince(now) <= tuning.pressWindow { continue }
                if links[i].round != nil {  // still busy: skip this beat
                    links[i].nextRound = due.addingTimeInterval(tuning.beat)
                    continue
                }
            }
            guard now.timeIntervalSince(links[i].rssiAt) <= tuning.rssiLife,
                  median(links[i].rssi) >= Double(tuning.nearRSSI) else { continue }
            do {
                let mine = try choose(on: i)
                try send(Wire.Kind.offer, mine.x + Wire.halfHash(mine.half), on: i)
                links[i].round = Round(started: now, said: mine.said, secret: mine.secret, half: mine.half)
                links[i].nextRound = now.addingTimeInterval(tuning.beat)
                links[i].active = now
            } catch { continue }  // cannot happen with our own keys; try again next time
        }
    }

    mutating func receive(_ packet: Data, on id: LinkID, at now: Date) {
        guard let i = index(id) else { return }
        do {
            guard let flag = packet.first, flag <= 1,
                  links[i].buffer.count + packet.count - 1 <= Wire.maxFrame else { throw Wire.Bad() }
            links[i].buffer.append(packet.dropFirst())
            guard flag == 1 else { return }
            let frame = links[i].buffer
            links[i].buffer = Data()
            if links[i].channel == nil {
                try greet(frame, on: i)
            } else {
                let plain = try links[i].channel!.open(frame)
                try message(plain, on: i, at: now)
            }
        } catch {
            drop(id, retryAfter: tuning.reconnectDelay)
        }
    }

    // MARK: HELLO and duplicate links

    private func hello(_ key: PrivateKey) -> Data {
        Data([Wire.Kind.hello, Wire.version]) + tag + key.publicKey.rawRepresentation
    }

    private mutating func greet(_ frame: Data, on i: Int) throws {
        let bytes = [UInt8](frame)
        guard bytes.count == 50, bytes[0] == Wire.Kind.hello, bytes[1] == Wire.version,
              Data(bytes[2..<18]) != tag  // a relay playing this phone back to itself
        else { throw Wire.Bad() }
        // The tag is not sealed, so a relay can change it on the way. The key it cannot change and still have
        // both ends agree, so a key of our own means we are talking to ourselves.
        let peerKey = Data(bytes[18...])
        guard !links.contains(where: { $0.key.publicKey.rawRepresentation == peerKey }) else { throw Wire.Bad() }
        let channel = try Channel(
            own: links[i].key, peerKey: peerKey, peerTag: Data(bytes[2..<18]),
            isCentral: links[i].id.isCentral)
        if !links[i].id.isCentral { write(hello(links[i].key), on: i) }
        links[i].channel = channel
        dropDuplicates(of: links[i].id, peerTag: channel.peerTag)
    }

    /// Both phones connect to each other; one link per pair is enough. Both sides pick the same one,
    /// and only the side that is central on the loser can disconnect it.
    private mutating func dropDuplicates(of new: LinkID, peerTag: Data) {
        for other in links where other.id != new && other.channel?.peerTag == peerTag {
            let loser: LinkID
            if other.match != nil || other.id.isCentral == new.isCentral {
                // Never give up a matched link; between two of the same kind keep the older.
                loser = (other.match != nil || index(other.id)! < index(new)!) ? new : other.id
            } else {
                // Keep the link whose central has the lower tag.
                let keepMine = tag.lexicographicallyPrecedes(peerTag)
                loser = new.isCentral == keepMine ? other.id : new
            }
            if loser.isCentral { drop(loser, retryAfter: tuning.duplicateDelay) }
            if loser == new { return }
        }
    }

    // MARK: Sealed messages

    private mutating func write(_ frame: Data, on i: Int) {
        for packet in Wire.packets(frame, maxPacket: links[i].maxPacket) {
            effects.append(.send(links[i].id, packet))
        }
    }

    private mutating func send(_ kind: UInt8, _ body: Data, on i: Int) throws {
        write(try links[i].channel!.seal(Data([kind]) + body), on: i)
    }

    /// Our side of a round. Yes and no look alike: the decoy is made either way, and only the base differs.
    private mutating func choose(on i: Int) throws -> (said: Press?, secret: PrivateKey, x: Data, half: Data) {
        let secret = try privateKey()
        let decoy = try privateKey().publicKey.rawRepresentation
        let channel = links[i].channel!
        let isPractice = links[i].id == Practice.link
        // One press is one match. Tags travel in the clear and can be copied, so no second yes after it.
        let yes = pressUntil != nil && !pressMatched && (press?.peerTag ?? channel.peerTag) == channel.peerTag
            && press?.isPractice == isPractice && practiceOn == isPractice
        // A peripheral sees the sign before it confirms, and could keep quiet to try for another one.
        // One lost packet is retried; after two the answer is no.
        let say = yes && (press?.unconfirmed ?? 0) < 2
        return (say ? press : nil, secret, try Wire.x25519(secret, say ? channel.yesBase : decoy), newHalf())
    }

    // The sign is made of z and one random half from each phone. Each half is fixed by its hash before the other
    // one is known, and stays hidden until its receiver has shown or committed to a z, so neither side can pick
    // the sign, or see it in time to answer no instead:
    //   OFFER    central     x, hash(half)
    //   ANSWER   peripheral  x, hash(half)
    //   COMMIT   central     hash(z)
    //   OPEN     peripheral  z
    //   OPEN     central     z, half
    //   CONFIRM  peripheral  half        (only when both said yes)
    // A changed app can still say yes to everyone, learn that the other side pressed, or pass both phones' bytes
    // along from far away. The answering side also has no signal reading for its central, so only the central
    // checks that the two are near: CoreBluetooth gives a peripheral none.
    private mutating func message(_ plain: Data, on i: Int, at now: Date) throws {
        let body = Data(plain.dropFirst())
        let isCentral = links[i].id.isCentral
        switch (plain.first, body.count) {
        case (Wire.Kind.offer, 64) where !isCentral && links[i].round == nil:
            let (said, secret, x, half) = try choose(on: i)
            let z = try Wire.x25519(secret, Data(body.prefix(32)))
            links[i].round = Round(started: now, said: said, z: z, half: half, peerHalfHash: Data(body.suffix(32)))
            links[i].active = now
            try send(Wire.Kind.answer, x + Wire.halfHash(half), on: i)

        case (Wire.Kind.answer, 64) where isCentral:
            guard var round = links[i].round, let secret = round.secret, round.z == nil else { throw Wire.Bad() }
            let z = try Wire.x25519(secret, Data(body.prefix(32)))
            round.z = z
            round.peerHalfHash = Data(body.suffix(32))
            links[i].round = round
            try send(Wire.Kind.commit, Wire.commitment(z), on: i)

        case (Wire.Kind.commit, 32) where !isCentral:
            guard let round = links[i].round, let z = round.z, round.peerCommit == nil else { throw Wire.Bad() }
            links[i].round!.peerCommit = body
            try send(Wire.Kind.open, z, on: i)

        case (Wire.Kind.open, 32) where isCentral:
            guard let round = links[i].round, let z = round.z, let peerHalfHash = round.peerHalfHash else {
                throw Wire.Bad()
            }
            links[i].round = nil
            let yes = body == z ? round.said : nil
            try leaveIfTaken(yes, on: i)
            try send(Wire.Kind.open, z + round.half, on: i)
            guard let yes else { return }
            bind(yes, on: i)
            if yes.start == press?.start { press!.unconfirmed += 1 }
            links[i].match = LinkMatch(press: yes, z: z, half: round.half, peerHalfHash: peerHalfHash)
            links[i].nextRound = now.addingTimeInterval(tuning.pressWindow)

        case (Wire.Kind.open, 64) where !isCentral:
            let z = Data(body.prefix(32)), peerHalf = Data(body.suffix(32))
            guard let round = links[i].round, let mine = round.z, let peerHalfHash = round.peerHalfHash,
                  round.peerCommit == Wire.commitment(z), peerHalfHash == Wire.halfHash(peerHalf)
            else { throw Wire.Bad() }
            links[i].round = nil
            // Too late, and the press may already have been called run out.
            let yes = z == mine ? round.said.flatMap { isInTime($0, at: now) ? $0 : nil } : nil
            try leaveIfTaken(yes, on: i)
            guard let yes else { return }
            bind(yes, on: i)
            links[i].match = LinkMatch(press: yes, z: mine, half: round.half, peerHalfHash: peerHalfHash)
            // This side has seen everything, so it is sure. The central waits to hear that.
            try send(Wire.Kind.confirm, round.half, on: i)
            store(Wire.sign(mine, central: peerHalf, peripheral: round.half), press: yes, at: now)

        case (Wire.Kind.confirm, 32) where isCentral:
            // An honest answer comes at once. A held one would show a match long after the press, to someone who by
            // then is looking at somebody else.
            guard let match = links[i].match, !match.confirmed, match.peerHalfHash == Wire.halfHash(body),
                  isInTime(match.press, at: now)
            else { throw Wire.Bad() }
            links[i].match!.confirmed = true
            store(Wire.sign(match.z, central: match.half, peripheral: body), press: match.press, at: now)

        default:
            throw Wire.Bad()
        }
    }

    private func isInTime(_ press: Press, at now: Date) -> Bool {
        abs(now.timeIntervalSince(press.start)) < checkSpan
    }

    /// Hang up if this press matched, or bound to another phone, while the round was in flight.
    private func leaveIfTaken(_ yes: Press?, on i: Int) throws {
        guard let yes, yes.start == press?.start else { return }
        let peerTag = links[i].channel!.peerTag
        if pressMatched || (press?.peerTag ?? peerTag) != peerTag { throw Wire.Bad() }
    }

    private mutating func bind(_ yes: Press, on i: Int) {
        if yes.start == press?.start { press!.peerTag = links[i].channel!.peerTag }
    }

    private mutating func store(_ sign: Data, press: Press, at now: Date) {
        // A press that found its match does not count against the hourly limit, and can't find another.
        guard let used = saved.presses.firstIndex(of: press.start) else { return }
        saved.presses.remove(at: used)
        let match = Match(id: sign, at: now, isPractice: press.isPractice)
        saved.matches.insert(match, at: 0)
        dirty = true
        effects.append(.matched(match))
    }
}

/// `values` must not be empty.
private func median(_ values: [Int]) -> Double {
    let sorted = values.sorted()
    return Double(sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
}

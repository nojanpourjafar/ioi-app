import Foundation
import WalkBy
import Testing

/// The app's loop: events into the engine, its effects into the practice person, the replies back in.
private struct App {
    var engine: Engine
    var practice: Practice
    var now = t0
    var effects: [Engine.Effect] = []

    init() throws {
        engine = try Engine(saved: nil, random: Seeded(state: 5))
        practice = try Practice()
        engine.practiceOn = true
        send(.setProfile(person("Ana")))
    }

    mutating func send(_ event: Engine.Event?) {
        var queue = event.map { [$0] } ?? []
        var first = true
        var steps = 0
        while first || !queue.isEmpty {
            first = false
            let results = queue.isEmpty ? [] : engine.handle(queue.removeFirst(), at: now)
            effects += results
            queue += practice.respond(to: results, at: now, isOn: engine.isOn)
            steps += 1
            if steps > 1000 {
                Issue.record("the practice person never stops talking")
                return
            }
        }
    }

    mutating func run(_ seconds: TimeInterval) {
        for _ in 0..<Int(seconds * 2) {
            now += 0.5
            send(.tick)
            send(nil)
        }
    }
}

@Test func switchOnPressAndMatchThePracticePerson() throws {
    var app = try App()
    app.send(.setOn(true))
    app.run(3)
    #expect(app.effects.matched.isEmpty)
    app.send(.press)
    app.run(5)
    let match = try #require(app.engine.matches.first)
    #expect(match.id == Practice.identity && match.firstName == Practice.firstName)
    #expect(app.effects.matched.count == 1)
}

@Test func thePracticePersonCanBeMatchedAgain() throws {
    var app = try App()
    app.send(.setOn(true))
    for round in 1...3 {
        app.run(25)
        app.send(.press)
        app.run(5)
        #expect(app.effects.matched.count == round)
    }
    app.send(.setOn(false))
    app.run(5)
    app.send(.setOn(true))
    app.run(2)
    app.send(.press)
    app.run(5)
    #expect(app.effects.matched.count == 4)
}

@Test func thePracticePersonShowsNothingWithoutAPress() throws {
    var app = try App()
    app.send(.setOn(true))
    app.run(120)
    #expect(app.effects.matched.isEmpty && app.effects.closes.isEmpty)
}

@Test func thePracticePersonComesBackAfterTheLinkCloses() throws {
    var app = try App()
    app.send(.setOn(true))
    app.run(3)
    // Something unreadable from the practice side: the engine hangs up.
    app.send(.received(Practice.link, Data([9])))
    #expect(app.effects.closes == [2])
    app.run(4)
    app.send(.press)
    app.run(5)
    #expect(app.effects.matched.count == 1)
}

import Testing

@testable import ClaudeNotch

@MainActor @Test func pillFlashesNewAlertsThenRests() async throws {
    func alert(_ kind: Alert.Kind) -> Alert {
        Alert(sessionID: "a", sessionName: "a", kind: kind, date: .now)
    }
    let store = Store()
    let model = NotchModel()
    var chimes: [Chime] = []
    model.chime = { chimes.append($0) }
    model.follow(store)

    let waiting = alert(.needsYou("permission prompt"))
    store.alerts = [waiting]
    #expect(model.flash == waiting)
    #expect(chimes == [.needsYou])
    store.alerts = []  // answered
    #expect(model.flash == nil)

    model.hovered = true
    store.alerts = [alert(.done)]
    #expect(model.flash == nil)
    model.hovered = false
    model.fullNotch = true
    store.alerts.insert(alert(.done), at: 0)
    #expect(model.flash == nil)

    model.fullNotch = false
    store.alerts.insert(alert(.done), at: 0)
    #expect(model.flash != nil)
    model.fullNotch = true  // switching style ends it
    #expect(model.flash == nil)
    model.fullNotch = false
    let done = alert(.done)
    store.alerts.insert(done, at: 0)
    #expect(model.flash == done)
    // the render tests share the main thread, so allow for delays
    for _ in 0..<40 where model.flash != nil { try await Task.sleep(for: .milliseconds(500)) }
    #expect(model.flash == nil)

    #expect(chimes.dropFirst().allSatisfy { $0 == .done })
    model.fullNotch = true
    chimes = []
    store.alerts.insert(alert(.limitReset), at: 0)
    #expect(chimes.isEmpty)
    // full style never flashes but still sounds, and waiting outranks finishing
    store.alerts.insert(contentsOf: [alert(.done), alert(.needsYou("input needed"))], at: 0)
    #expect(chimes == [.needsYou])
}

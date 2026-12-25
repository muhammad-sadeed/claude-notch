import Foundation
import Testing
@testable import ClaudeNotch

private func session(_ id: String, _ state: Session.State) -> Session {
    Session(id: id, name: id, folder: id, state: state, startedAt: .distantPast)
}

@Test func decodesMapsAndSortsSkippingMalformed() throws {
    let json = """
    [{"sessionId":"i","cwd":"/a/idle","status":"idle","startedAt":3000},
     {"sessionId":"w","id":"short","name":"short","cwd":"/a/app","state":"working","startedAt":1000},
     {"sessionId":"bad","pid":"nope"}, 7,
     {"sessionId":"n","name":"named","status":"waiting","waitingFor":"permission prompt"},
     {"sessionId":"b","status":"idle","state":"blocked","startedAt":2000},
     {"sessionId":"w2","status":"busy","startedAt":2000}]
    """
    let s = try #require(Store.decodeSessions(Data(json.utf8)))
    #expect(s.map(\.id) == ["b", "n", "w2", "w", "i"])
    #expect(s.map(\.state) == [.needsYou("input needed"), .needsYou("permission prompt"), .working, .working, .idle])
    #expect(s[3].name == "app")
    #expect(s[1].name == "named")
    #expect(s.map(\.job) == [nil, nil, nil, "short", nil])
    #expect(Store.decodeSessions(Data("oops".utf8)) == nil)
}

@MainActor @Test func alertTransitions() {
    let store = Store()
    store.apply([session("a", .needsYou("x")), session("b", .working)])
    #expect(store.alerts.isEmpty)  // first load

    store.apply([session("a", .needsYou("x")), session("b", .idle), session("c", .needsYou("y"))])
    #expect(store.alerts.map(\.sessionID) == ["b", "c"])
    #expect(store.alerts.map(\.kind) == [.done, .needsYou("y")])

    store.apply([session("b", .needsYou("z"))])  // c disappears
    #expect(store.alerts.map(\.kind) == [.needsYou("z"), .done])

    store.apply([session("b", .working)])
    #expect(store.alerts.map(\.kind) == [.done])

    store.apply([session("b", .needsYou("z"))])
    store.apply([session("b", .idle)])  // answered and finished between two polls
    #expect(store.alerts.map(\.kind) == [.done, .done])
    store.apply([session("b", .idle), session("new", .idle)])
    #expect(store.alerts.count == 2)
}

@Test func expiredWindowsBecomeNil() throws {
    let json = #"{"five_hour":{"used_percentage":40,"resets_at":100},"seven_day":{"used_percentage":5,"resets_at":900},"updated_at":50}"#
    let usage = try #require(Store.decodeUsage(Data(json.utf8)))
    let now = Store.expire(usage, now: Date(timeIntervalSince1970: 500))
    #expect(now.fiveHour == nil)
    #expect(now.sevenDay?.usedPercent == 5)
}

@Test func saveUsageMergesPerWindow() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let file = dir.appending(path: "usage.json")
    defer { try? FileManager.default.removeItem(at: dir) }

    func save(_ input: String) throws {
        let p = Process()
        p.executableURL = root.appending(path: "save-usage.sh")
        p.environment = ["CLAUDE_NOTCH_USAGE_FILE": file.path]
        let stdin = Pipe(), out = Pipe()
        p.standardInput = stdin
        p.standardOutput = out
        p.standardError = out
        try p.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        #expect(out.fileHandleForReading.readDataToEndOfFile().isEmpty)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }
    func limits(_ five: (Int, Int), _ seven: (Int, Int)? = nil) -> String {
        let s = seven.map { #","seven_day":{"used_percentage":\#($0.0),"resets_at":\#($0.1)}"# } ?? ""
        return #"{"rate_limits":{"five_hour":{"used_percentage":\#(five.0),"resets_at":\#(five.1)}\#(s)}}"#
    }
    func percents() throws -> [Double?] {
        let u = try #require(Store.decodeUsage(try Data(contentsOf: file)))
        return [u.fiveHour?.usedPercent, u.sevenDay?.usedPercent]
    }

    try save("{}")
    try save("not json")
    #expect(!FileManager.default.fileExists(atPath: file.path))

    try save(limits((50, 1000), (20, 9000)))
    try save(limits((10, 1030)))             // same window, lower: keep old; absent window kept
    #expect(try percents() == [50, 20])
    try save(limits((60, 970), (99, 8000)))  // same window, higher wins; older window loses
    #expect(try percents() == [60, 20])
    try save(limits((5, 2000)))              // newer window wins
    #expect(try percents() == [5, 20])

    try Data("{corrupt".utf8).write(to: file)
    try save(limits((7, 100)))
    #expect(try percents() == [7, nil])
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["usage.json"])
}

@Test func limitsWarnOncePerStepAndWhenTheyReset() {
    let now = Date()
    func usage(_ percent: Double?, resets: TimeInterval = 600) -> Usage {
        Usage(fiveHour: percent.map { Limit(usedPercent: $0, resetsAt: now + resets) }, sevenDay: nil, updatedAt: now)
    }
    func kinds(_ old: Usage?, _ new: Usage) -> [Alert.Kind] {
        Store.limitAlerts(old: old, new: new, now: now).map(\.kind)
    }
    #expect(kinds(nil, usage(95)) == [])  // first load
    #expect(kinds(usage(70), usage(74)) == [])
    #expect(kinds(usage(74), usage(75)) == [.limitHigh(75)])
    #expect(kinds(usage(75), usage(80)) == [])
    #expect(kinds(usage(80), usage(91)) == [.limitHigh(91)])
    #expect(kinds(usage(91, resets: -1), usage(nil)) == [.limitReset])
    #expect(kinds(usage(91), usage(2, resets: 18000)) == [.limitReset])
    #expect(kinds(usage(40, resets: -1), usage(nil)) == [])  // a quiet window resetting is not news
}

@Test func findsOwnParentProcess() {
    #expect(Jump.process(getpid())?.parent == getppid())
    #expect(Jump.quoted("it's") == #"'it'\''s'"#)
}

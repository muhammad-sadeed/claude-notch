import AppKit
import SwiftUI
import Testing

@testable import ClaudeNotch

private let snapshotDir = ProcessInfo.processInfo.environment["NOTCH_SNAPSHOT_DIR"]

@MainActor @Test(.enabled(if: snapshotDir != nil))
func snapshots() throws {
    let dir = URL(fileURLWithPath: snapshotDir!, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    _ = NSApplication.shared

    let now = Date()
    func session(_ name: String, _ folder: String, _ state: Session.State, _ minutes: Double) -> Session {
        Session(id: name, name: name, folder: folder, state: state, startedAt: now - minutes * 60)
    }
    func alert(_ name: String, _ kind: ClaudeNotch.Alert.Kind, _ minutes: Double) -> ClaudeNotch.Alert {
        ClaudeNotch.Alert(sessionID: name, sessionName: name, kind: kind, date: now - minutes * 60)
    }
    func usage(_ five: Double?, _ week: Double?) -> Usage {
        Usage(
            fiveHour: five.map { Limit(usedPercent: $0, resetsAt: now + 134.5 * 60) },
            sevenDay: week.map { Limit(usedPercent: $0, resetsAt: now + 3 * 86400) },
            updatedAt: now)
    }

    let working = [
        session("claude-notch", "claude-notch", .working, 12),
        session("landing page", "marketing-site", .idle, 95),
    ]
    let four = [
        session("web-store", "web-store", .needsYou("permission prompt"), 41),
        session("claude-notch", "claude-notch", .working, 12),
        session("fix flaky tests", "api-server", .working, 3),
        session("landing page", "marketing-site", .idle, 95),
    ]
    let recent = [
        alert("web-store", .needsYou("permission prompt"), 0.2),
        alert("docs", .done, 8),
    ]
    let longName = "refactor-the-entire-authentication-and-billing-pipeline"

    func shoot(
        _ name: String, sessions: [Session] = [], usage: Usage? = nil,
        alerts: [ClaudeNotch.Alert] = [], problem: String? = nil, camera: Bool = false,
        hovered: Bool = false, full: Bool = false, flash: ClaudeNotch.Alert? = nil, height: CGFloat = 80
    ) throws {
        let store = Store()
        store.sessions = sessions
        store.usage = usage
        store.alerts = alerts
        store.problem = problem
        let model = NotchModel()
        if camera { model.metrics = NotchMetrics(notchWidth: 185, height: 32) }
        model.hovered = hovered
        model.fullNotch = full
        model.flash = flash

        let size = CGSize(width: 500, height: height)
        let view = ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(hex: 0xE9B08F), Color(hex: 0x8C7BA8)], startPoint: .topLeading,
                endPoint: .bottomTrailing)
            NotchView(store: store, model: model)
            // stands in for the camera housing so anything underneath it is obvious
            if camera { Color(hex: 0x3A1010).opacity(0.85).frame(width: 185, height: 32) }
        }
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        RunLoop.main.run(until: Date() + 0.4)

        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    try shoot("1-closed", sessions: working)
    try shoot("1-closed-waiting", sessions: four)
    try shoot("2-full-idle", sessions: [session("landing page", "site", .idle, 5)], full: true)
    try shoot("2-full-working", sessions: working, usage: usage(14, 2), full: true)
    try shoot("2-full-needs-you", sessions: four, usage: usage(100, 100), full: true)
    try shoot("8-camera-full", sessions: four, usage: usage(95, 78), camera: true, full: true)
    try shoot(
        "5-open", sessions: four, usage: usage(43, 18), alerts: recent, hovered: true, height: 420)
    try shoot("6-open-empty", hovered: true, height: 260)
    try shoot(
        "7-open-hot-long",
        sessions: [
            session(longName, "a-very-long-monorepo-folder-name", .needsYou("waiting for your answer to a question about the schema"), 1500)
        ] + four + [session("data import", "etl", .idle, 0), session("release notes", "docs", .working, 61)],
        usage: usage(95, 78), alerts: [alert(longName, .done, 2)] + recent, hovered: true, height: 540)
    try shoot("3-flash-needs-you", sessions: four, flash: recent[0])
    try shoot("3-flash-done", sessions: working, flash: alert("checkout page redesign", .done, 0))
    try shoot("3-flash-limit", sessions: working, flash: alert("5-hour limit", .limitHigh(91), 0))
    try shoot("8-camera-flash", sessions: four, camera: true, flash: alert(longName, .needsYou("input needed"), 0))
    try shoot("8-camera-closed", sessions: four, camera: true)
    try shoot(
        "8-camera-open", sessions: four, usage: usage(62, nil), alerts: recent,
        problem: "can't read ~/.claude/sessions", camera: true, hovered: true, height: 540)
}

/// One row per animation, a frame per column.
@MainActor @Test(.enabled(if: snapshotDir != nil))
func clawdSheet() throws {
    let routines = (0..<5).map { (Clawd.Mood.working, $0 * ClawdPose.routine, $0 == 4 ? 3 : 1) }
    let rows = routines + [(.needsYou, 0, 1), (.done, 0, 1), (.idle, 0, 5)]
    let sheet = VStack(spacing: 12) {
        ForEach(rows.indices, id: \.self) { row in
            HStack(spacing: 16) {
                ForEach(0..<6) { frame in
                    ClawdShape(pose: .at(rows[row].1 + frame * rows[row].2, rows[row].0))
                        .fill(Theme.orange, style: FillStyle(eoFill: true))
                        .frame(width: 80, height: 48)
                }
            }
        }
    }
    .padding(16)
    .background(.black)
    let image = try #require(ImageRenderer(content: sheet).cgImage)
    let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try png.write(to: URL(fileURLWithPath: snapshotDir!).appendingPathComponent("9-clawd.png"))
}

/// The README's animation: working, needs you, done and idle side by side.
@MainActor @Test(.enabled(if: snapshotDir != nil))
func clawdGIF() throws {
    let ticks = 5 * ClawdPose.routine
    let url = URL(fileURLWithPath: snapshotDir!).appendingPathComponent("clawd.gif")
    let gif = try #require(CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, ticks, nil))
    CGImageDestinationSetProperties(gif, ["{GIF}": ["LoopCount": 0]] as CFDictionary)
    for tick in 0..<ticks {
        let frame = HStack(spacing: 40) {
            ForEach([Clawd.Mood.working, .needsYou, .done, .idle], id: \.self) { mood in
                ClawdShape(pose: .at(tick, mood))
                    .fill(Theme.orange, style: FillStyle(eoFill: true))
                    .frame(width: 120, height: 72)
            }
        }
        .padding(24)
        .background(.black)
        let image = try #require(ImageRenderer(content: frame).cgImage)
        CGImageDestinationAddImage(gif, image, ["{GIF}": ["DelayTime": ClawdPose.frame]] as CFDictionary)
    }
    #expect(CGImageDestinationFinalize(gif))
}

@Test func clawdNeverLeavesHisCanvas() {
    let canvas = CGRect(origin: .zero, size: ClawdShape.grid)
    for mood in [Clawd.Mood.idle, .working, .needsYou, .done] {
        for tick in 0..<200 {
            #expect(canvas.contains(ClawdShape(pose: .at(tick, mood)).path(in: canvas).boundingRect))
        }
    }
}

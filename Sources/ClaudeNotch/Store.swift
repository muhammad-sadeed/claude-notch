import Foundation

@MainActor final class Store: ObservableObject {
    @Published var sessions: [Session] = []
    @Published var usage: Usage?          // nil = never connected
    @Published var alerts: [Alert] = []   // newest first, max 20
    @Published var problem: String?       // short human text, e.g. "can't find claude"

    private var timer: Timer?
    private var running = false
    private var loaded = false
    private var lastRun = Date.distantPast
    private var sessionsChanged: Date?
    private var usageChanged: Date?
    private var fileUsage: Usage?         // as on disk, before expiry

    init() {}

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func dismiss(_ alert: Alert) {
        alerts.removeAll { $0.id == alert.id }
    }

    private func tick() {
        readUsage()

        let dir = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let changed = files.compactMap { Self.modified($0.path) }.max()
        guard !running, changed != sessionsChanged || Date().timeIntervalSince(lastRun) >= 15 else { return }
        running = true
        sessionsChanged = changed
        lastRun = Date()
        Task {
            await refresh()
            running = false
        }
    }

    func refresh() async {
        let result = await Task.detached { Self.runCLI() }.value
        switch result {
        case .success(let new):
            apply(new)
            if problem != nil { problem = nil }
        case .failure(let failure):
            if problem != failure.text { problem = failure.text }
        }
    }

    func apply(_ new: [Session]) {
        let added = Self.newAlerts(old: loaded ? sessions : nil, new: new)
        loaded = true
        let waiting = Set(new.filter(\.needsYou).map(\.id))
        var kept = alerts.filter {
            if case .needsYou = $0.kind { waiting.contains($0.sessionID) } else { true }
        }
        kept = Array((added + kept).prefix(20))
        if kept != alerts { alerts = kept }
        if new != sessions { sessions = new }
    }

    /// `old == nil` is the first load, which is not news.
    nonisolated static func newAlerts(old: [Session]?, new: [Session], now: Date = Date()) -> [Alert] {
        guard let old else { return [] }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return new.compactMap { session in
            let previous = before[session.id]
            let kind: Alert.Kind
            switch session.state {
            case .needsYou(let reason) where previous?.needsYou != true: kind = .needsYou(reason)
            // straight from needsYou too: it can be answered and finish between two polls
            case .idle where previous != nil && previous?.state != .idle: kind = .done
            default: return nil
            }
            return Alert(sessionID: session.id, sessionName: session.name, kind: kind, date: now)
        }
    }

    // MARK: Sessions

    private struct Entry: Decodable {
        let pid: Int?
        let id, sessionId, cwd, name, status, state, waitingFor: String?
        let startedAt: Double?
    }

    private struct Lossy: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) { entry = try? Entry(from: decoder) }
    }

    /// nil when the output is not a JSON array.
    nonisolated static func decodeSessions(_ data: Data) -> [Session]? {
        guard let list = try? JSONDecoder().decode([Lossy].self, from: data) else { return nil }
        let sessions: [Session] = list.compactMap { item in
            guard let e = item.entry, let id = e.sessionId ?? e.id ?? e.pid.map(String.init) else { return nil }
            let folder = e.cwd.map { URL(filePath: $0).lastPathComponent } ?? ""
            var name = e.name ?? ""
            if name.isEmpty || name == e.id { name = folder.isEmpty ? id : folder }
            let state: Session.State =
                e.status == "waiting" || e.state == "blocked" ? .needsYou(e.waitingFor ?? "input needed")
                : e.status == "busy" || e.state == "working" ? .working : .idle
            return Session(id: id, name: name, folder: folder, state: state,
                           startedAt: Date(timeIntervalSince1970: (e.startedAt ?? 0) / 1000),
                           pid: e.pid.flatMap(Int32.init(exactly:)), job: e.id)
        }
        return sessions.sorted { ($0.rank, $1.startedAt) < ($1.rank, $0.startedAt) }
    }

    private struct Failure: Error { let text: String }

    nonisolated static var claudePath: String? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private nonisolated static func runCLI() -> Result<[Session], Failure> {
        guard let path = claudePath else {
            return .failure(Failure(text: "can't find claude"))
        }
        let process = Process()
        process.executableURL = URL(filePath: path)
        process.arguments = ["agents", "--json"]
        // npm installs start with `env node`, which a Finder-launched app's PATH lacks.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        process.environment = env
        // A file, not a pipe: a leftover child holding a pipe open would block the read forever.
        let outURL = FileManager.default.temporaryDirectory.appending(path: "claude-notch-\(UUID().uuidString).json")
        FileManager.default.createFile(atPath: outURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: outURL) }
        guard let out = try? FileHandle(forWritingTo: outURL) else {
            return .failure(Failure(text: "can't write a temp file"))
        }
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return .failure(Failure(text: "can't run claude")) }
        let timeout = DispatchWorkItem { kill(process.processIdentifier, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        process.waitUntilExit()
        timeout.cancel()
        let data = (try? Data(contentsOf: outURL)) ?? Data()
        if process.terminationReason == .uncaughtSignal { return .failure(Failure(text: "claude timed out")) }
        guard process.terminationStatus == 0, let sessions = decodeSessions(data) else {
            return .failure(Failure(text: "claude agents failed"))
        }
        return .success(sessions)
    }

    // MARK: Usage

    private func readUsage() {
        let path = ProcessInfo.processInfo.environment["CLAUDE_NOTCH_USAGE_FILE"]
            ?? NSHomeDirectory() + "/Library/Application Support/ClaudeNotch/usage.json"
        let changed = Self.modified(path)
        if changed != usageChanged {
            usageChanged = changed
            if changed == nil {
                fileUsage = nil
            } else if let data = FileManager.default.contents(atPath: path), let new = Self.decodeUsage(data) {
                fileUsage = new
            }
        }
        let current = fileUsage.map { Self.expire($0, now: Date()) }
        guard current != usage else { return }
        let added = Self.limitAlerts(old: usage, new: current)
        usage = current
        guard !added.isEmpty else { return }
        let replaced = Set(added.map(\.sessionID))
        alerts = Array((added + alerts.filter { !replaced.contains($0.sessionID) }).prefix(20))
    }

    /// Warns at 75% and 90%, and says when a window that got that far has reset.
    nonisolated static func limitAlerts(old: Usage?, new: Usage?, now: Date = Date()) -> [Alert] {
        guard let old else { return [] }  // the first load is not news
        func alert(_ name: String, _ old: Limit?, _ new: Limit?) -> Alert? {
            let sameWindow = abs((old?.resetsAt ?? .distantPast).timeIntervalSince(new?.resetsAt ?? .distantPast)) <= 60
            let before = old?.level ?? 0
            let kind: Alert.Kind
            if let new, new.level > (sameWindow ? before : 0) {
                kind = .limitHigh(new.shown)
            } else if before > 0, let end = old?.resetsAt, new == nil ? end <= now : !sameWindow {
                kind = .limitReset
            } else {
                return nil
            }
            return Alert(sessionID: name, sessionName: name, kind: kind, date: now)
        }
        return [
            alert("5-hour limit", old.fiveHour, new?.fiveHour), alert("weekly limit", old.sevenDay, new?.sevenDay),
        ].compactMap { $0 }
    }

    private struct UsageFile: Decodable {
        struct Window: Decodable { let used_percentage: Double; let resets_at: Double? }
        let five_hour, seven_day: Window?
        let updated_at: Double
    }

    nonisolated static func decodeUsage(_ data: Data) -> Usage? {
        guard let file = try? JSONDecoder().decode(UsageFile.self, from: data) else { return nil }
        func limit(_ w: UsageFile.Window?) -> Limit? {
            w.map { Limit(usedPercent: $0.used_percentage, resetsAt: $0.resets_at.map(Date.init(timeIntervalSince1970:))) }
        }
        return Usage(fiveHour: limit(file.five_hour), sevenDay: limit(file.seven_day),
                     updatedAt: Date(timeIntervalSince1970: file.updated_at))
    }

    nonisolated static func expire(_ usage: Usage, now: Date) -> Usage {
        func live(_ l: Limit?) -> Limit? { l?.resetsAt.map { $0 <= now } == true ? nil : l }
        return Usage(fiveHour: live(usage.fiveHour), sevenDay: live(usage.sevenDay), updatedAt: usage.updatedAt)
    }

    private nonisolated static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}

private extension Session {
    var needsYou: Bool { rank == 0 }
    var rank: Int {
        switch state {
        case .needsYou: 0
        case .working: 1
        case .idle: 2
        }
    }
}

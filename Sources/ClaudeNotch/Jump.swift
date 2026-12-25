import AppKit

/// Brings a session's terminal forward, or opens a background session in a new one.
enum Jump {
    // Arguments, not string building: session names are free text.
    private static let script = """
        on run argv
            set {wantedTTY, wantedTitle, attachCommand} to argv
            tell application "Terminal"
                repeat with w in windows
                    try
                        -- a window is named after its selected tab
                        set found to wantedTitle is not "" and name of w contains wantedTitle
                        if wantedTTY is not "" then
                            repeat with t in tabs of w
                                if tty of t is wantedTTY then
                                    set selected of t to true
                                    set found to true
                                end if
                            end repeat
                        end if
                        if found then
                            set miniaturized of w to false
                            set frontmost of w to true
                            activate
                            return
                        end if
                    end try
                end repeat
                if attachCommand is not "" then do script attachCommand
                activate
            end tell
        end run
        """

    static func to(_ session: Session) {
        var tty = "", title = "", attach = ""
        if let job = session.job {
            // Claude Code titles the tab "folder — ◑ name — claude"
            if session.name != session.folder { title = " \(session.name) — " }
            if let claude = Store.claudePath { attach = "\(quoted(claude)) attach \(quoted(job))" }
        } else {
            guard let pid = session.pid, let app = owner(of: pid) else { return NSSound.beep() }
            // shortcut: only Terminal can be told which tab; add iTerm2 etc. if someone uses them
            guard app.bundleIdentifier == "com.apple.Terminal" else {
                if let url = app.bundleURL {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init())
                }
                return
            }
            tty = process(pid)?.tty ?? ""
        }
        run([tty, title, attach])
    }

    private static func run(_ arguments: [String]) {
        let osascript = Process()
        osascript.executableURL = URL(filePath: "/usr/bin/osascript")
        osascript.arguments = ["-e", script] + arguments
        osascript.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        osascript.standardError = errors
        osascript.terminationHandler = { finished in
            guard finished.terminationStatus != 0 else { return }
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            // -1743: the user has not allowed controlling Terminal
            DispatchQueue.main.async { message.contains("-1743") ? explain() : NSSound.beep() }
        }
        do { try osascript.run() } catch { NSSound.beep() }
    }

    private static func explain() {
        let alert = NSAlert()
        alert.messageText = "Claude Notch couldn't switch to Terminal"
        alert.informativeText =
            "Allow it under System Settings › Privacy & Security › Automation, then click the session again."
        NSApp.activate()
        alert.runModal()
    }

    static func quoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The app whose window the process runs in.
    private static func owner(of pid: Int32) -> NSRunningApplication? {
        var pid = pid
        while pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
            guard let parent = process(pid)?.parent else { return nil }
            pid = parent
        }
        return nil
    }

    static func process(_ pid: Int32) -> (parent: Int32, tty: String?)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let tty = devname(info.kp_eproc.e_tdev, S_IFCHR).map { "/dev/" + String(cString: $0) }
        return (info.kp_eproc.e_ppid, tty)
    }
}

import AppKit
import Combine

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = Store()
    private let model = NotchModel()
    private var panel: NotchPanel?
    private var statusItem: NSStatusItem?
    private var iconTimer: Timer?
    private var moodWatch: AnyCancellable?
    private let pillItem = NSMenuItem(title: "Pill", action: #selector(pickStyle), keyEquivalent: "")
    private let fullItem = NSMenuItem(title: "Full Notch", action: #selector(pickStyle), keyEquivalent: "")

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.fullNotch = UserDefaults.standard.bool(forKey: "fullNotch")
        model.follow(store)
        panel = NotchPanel(store: store, model: model)
        store.start()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Notch Style"))
        for style in [pillItem, fullItem] {
            style.target = self
            menu.addItem(style)
        }
        markStyle()
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Claude Notch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        moodWatch = store.$sessions.combineLatest(model.$flash)
            .map { Clawd.Mood($0, flash: $1) }
            .removeDuplicates()
            .sink { [weak self] in self?.animateIcon($0) }
    }

    private func animateIcon(_ mood: Clawd.Mood) {
        iconTimer?.invalidate()
        iconTimer = nil
        statusItem?.button?.image = Clawd.menuBarIcon(.still(mood))
        guard mood != .idle else { return }
        // macOS redraws the whole menu bar item for each frame, so he plays 2 s out of every 12.
        // 60 ticks also steps through all the working routines.
        var tick = 0
        var shown = ClawdPose.still(mood)
        iconTimer = Timer.scheduledTimer(withTimeInterval: ClawdPose.frame, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let moving = (mood == .done || tick % 60 < 10)
                    && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                let pose = moving ? ClawdPose.at(tick, mood) : .still(mood)
                tick += 1
                guard pose != shown else { return }
                shown = pose
                self?.statusItem?.button?.image = Clawd.menuBarIcon(pose)
            }
        }
    }

    @objc private func pickStyle(_ sender: NSMenuItem) {
        model.fullNotch = sender === fullItem
        UserDefaults.standard.set(model.fullNotch, forKey: "fullNotch")
        markStyle()
    }

    private func markStyle() {
        pillItem.state = model.fullNotch ? .off : .on
        fullItem.state = model.fullNotch ? .on : .off
    }
}

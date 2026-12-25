import AppKit
import Combine
import ServiceManagement

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = Store()
    private let model = NotchModel()
    private var panel: NotchPanel?
    private var statusItem: NSStatusItem?
    private var iconTimer: Timer?
    private var moodWatch: AnyCancellable?
    private let pillItem = NSMenuItem(title: "Pill", action: #selector(pickStyle), keyEquivalent: "")
    private let fullItem = NSMenuItem(title: "Full Notch", action: #selector(pickStyle), keyEquivalent: "")

    private let soundItem = NSMenuItem(
        title: "Sound When Claude Needs You", action: #selector(toggleSound), keyEquivalent: "")
    private let doneSoundItem = NSMenuItem(
        title: "Sound When Claude Is Done", action: #selector(toggleSound), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Chime.needsYou.rawValue: true, Chime.done.rawValue: true])
        model.chime = { [weak self] in self?.play($0) }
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
        for item in [soundItem, doneSoundItem] {
            item.target = self
            menu.addItem(item)
        }
        loginItem.target = self
        menu.addItem(loginItem)
        menu.delegate = self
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

    // read each time: it can also be changed in System Settings
    func menuNeedsUpdate(_ menu: NSMenu) {
        soundItem.state = isOn(.needsYou) ? .on : .off
        doneSoundItem.state = isOn(.done) ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func isOn(_ chime: Chime) -> Bool { UserDefaults.standard.bool(forKey: chime.rawValue) }

    @objc private func toggleSound(_ sender: NSMenuItem) {
        let chime = sender === soundItem ? Chime.needsYou : .done
        UserDefaults.standard.set(!isOn(chime), forKey: chime.rawValue)
        play(chime)  // a preview when turned on, silent when turned off
    }

    private func play(_ chime: Chime) {
        guard isOn(chime), let sound = NSSound(named: chime == .needsYou ? "Glass" : "Pop") else { return }
        sound.volume = chime == .needsYou ? 0.4 : 0.25
        sound.stop()  // play() does nothing while the last one still rings
        sound.play()
    }

    @objc private func toggleLogin() {
        let app = SMAppService.mainApp
        if app.status == .requiresApproval { return SMAppService.openSystemSettingsLoginItems() }
        do {
            if app.status == .enabled { try app.unregister() } else { try app.register() }
            if app.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    private func markStyle() {
        pillItem.state = model.fullNotch ? .off : .on
        fullItem.state = model.fullNotch ? .on : .off
    }
}

import AppKit
import SwiftUI

private final class HostingView: NSHostingView<NotchView> {
    // the panel is never key, so without this the first click would be swallowed
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // keeps mouse-moved events coming while another app is active
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo != nil }.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self,
                userInfo: ["notch": true]))
    }
}

final class NotchPanel: NSPanel {
    private let model: NotchModel
    private var monitors: [Any] = []

    init(store: Store, model: NotchModel) {
        self.model = model
        super.init(
            contentRect: CGRect(origin: .zero, size: NotchModel.panelSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        level = .mainMenu + 3
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true

        let host = HostingView(rootView: NotchView(store: store, model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []  // draw under the menu bar and camera, up to the screen edge
        contentView = host

        reposition()
        NotificationCenter.default.addObserver(
            self, selector: #selector(reposition),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
                MainActor.assumeIsolated { self?.track() }
            },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                MainActor.assumeIsolated { self?.track() }
                return event
            },
        ].compactMap { $0 }
        orderFrontRegardless()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // AppKit would otherwise push the window below the menu bar
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    private func track() {
        let size = model.shapeSize
        let p = NSEvent.mouseLocation
        // inclusive: a pointer pushed against the top of the screen sits exactly on maxY
        let inside = abs(p.x - frame.midX) <= size.width / 2
            && p.y >= frame.maxY - size.height && p.y <= frame.maxY
        ignoresMouseEvents = !inside
        model.pointer(inside: inside)
    }

    @objc private func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
            ?? NSScreen.screens.first
        else { return }
        var metrics = NotchMetrics()
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea,
            let right = screen.auxiliaryTopRightArea
        {
            metrics.notchWidth = screen.frame.width - left.width - right.width
            metrics.height = screen.safeAreaInsets.top
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            if menuBar > 0 { metrics.height = menuBar }  // 0 when the menu bar auto-hides
        }
        model.metrics = metrics
        setFrameOrigin(
            CGPoint(x: screen.frame.midX - frame.width / 2, y: screen.frame.maxY - frame.height))
    }
}

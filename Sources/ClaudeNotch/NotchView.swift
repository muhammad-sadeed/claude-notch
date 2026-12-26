import Combine
import SwiftUI

struct NotchMetrics: Equatable {
    var notchWidth: CGFloat = 0  // camera housing width; 0 when the screen has none
    var height: CGFloat = 30
    var hasCamera: Bool { notchWidth > 0 }
}

/// The raw value is the key of its on/off setting.
enum Chime: String {
    case needsYou = "sound", done = "doneSound"
}

@MainActor final class NotchModel: ObservableObject {
    static let panelSize = CGSize(width: 480, height: 520)

    @Published var metrics = NotchMetrics()
    @Published var hovered = false
    /// At rest: a solid notch with Clawd in it, instead of the empty pill.
    @Published var fullNotch = false { didSet { flash = nil } }
    /// The alert the pill is briefly showing as a full notch.
    @Published var flash: Alert?
    /// Visible shape plus the gap above it, for click-through and hover testing.
    @Published var shapeSize = CGSize.zero

    /// Called when a session starts waiting or finishes, in either style and even while open.
    var chime: (Chime) -> Void = { _ in }

    private var closeTask: Task<Void, Never>?
    private var flashTask: Task<Void, Never>?
    private var seen: Set<UUID> = []
    private var subscription: AnyCancellable?

    func follow(_ store: Store) {
        subscription = store.$alerts.sink { [weak self] in self?.received($0) }
    }

    private func received(_ alerts: [Alert]) {
        let new = alerts.filter { !seen.contains($0.id) }
        let fresh = new.first
        if new.contains(where: { if case .needsYou = $0.kind { true } else { false } }) {
            chime(.needsYou)
        } else if new.contains(where: { $0.kind == .done }) {
            chime(.done)
        }
        seen.formUnion(alerts.map(\.id))
        // answered or dismissed before the flash ended
        if let flash, !alerts.contains(flash) { self.flash = nil }
        guard let fresh, !fullNotch, !hovered else { return }
        flash = fresh
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            flash = nil
        }
    }

    func pointer(inside: Bool) {
        if inside {
            closeTask?.cancel()
            closeTask = nil
            if !hovered { hovered = true }
            if flash != nil { flash = nil }  // the open view lists it
        } else if hovered, closeTask == nil {
            closeTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                hovered = false
                closeTask = nil
            }
        }
    }
}

struct NotchView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: NotchModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var open: Bool { model.hovered }
    private var flash: Alert? { open ? nil : model.flash }
    private var pill: Bool { !open && !model.fullNotch && flash == nil }
    private var metrics: NotchMetrics { model.metrics }

    // HeyClicky's pill: 60x8, 4 pt from the top, once the outline adds half a point on each side
    private static let pillSize = CGSize(width: 59, height: 7)

    // a negative top radius rounds the corners outward, which makes the pill
    private var radii: (top: CGFloat, bottom: CGFloat) {
        if open { return (19, 24) }
        return pill ? (-Self.pillSize.height / 2, Self.pillSize.height / 2) : (6, 14)
    }

    private var width: CGFloat {
        if pill { return Self.pillSize.width }
        if flash != nil { return metrics.hasCamera ? metrics.notchWidth + 2 * 140 : 320 }
        if !open {
            // equal ears either side of a real camera; the limits need wider ones
            let ear: CGFloat = store.usage == nil ? 42 : 120
            return metrics.hasCamera ? metrics.notchWidth + 2 * ear : max(190, 2 * ear)
        }
        // wider around a camera so the header text fits in the ears
        return metrics.hasCamera ? 460 : 420
    }

    /// Space above the pill, which hangs just below a real camera.
    private var gap: CGFloat {
        if !pill { return 0 }
        return (metrics.hasCamera ? metrics.height : 0) + 4.5
    }

    private var stripHeight: CGFloat {
        metrics.hasCamera || !open ? metrics.height : max(metrics.height, 40)
    }

    private var waiting: Int {
        store.sessions.filter { if case .needsYou = $0.state { true } else { false } }.count
    }

    @ViewBuilder private func limit(_ window: String, _ limit: Limit?) -> some View {
        if let limit {
            Text("\(Text(window).fontWeight(.regular).foregroundStyle(Theme.muted)) \(limit.shown)%")
                .foregroundStyle(limit.warning ?? Theme.text)
                .fixedSize()
        }
    }

    private var restingLabel: String {
        var parts = ["Claude Notch", sessionCount]
        if waiting > 0 { parts.append(needCount) }
        if let l = store.usage?.fiveHour { parts.append("5-hour limit \(l.shown)%") }
        if let l = store.usage?.sevenDay { parts.append("weekly limit \(l.shown)%") }
        return parts.joined(separator: ", ")
    }

    private var sessionCount: String {
        store.sessions.count == 1 ? "1 session" : "\(store.sessions.count) sessions"
    }

    private var needCount: String { waiting == 1 ? "1 needs you" : "\(waiting) need you" }

    private var contentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(reduceMotion ? 0 : 0.08)),
            removal: .opacity.animation(.easeOut(duration: 0.08)))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !pill {
                strip.transition(contentTransition).accessibilityHidden(!open)
            }
            if open {
                Capped(height: NotchModel.panelSize.height - 16 - stripHeight) {
                    ViewThatFits(in: .vertical) {
                        OpenContent(store: store)
                        ScrollView { OpenContent(store: store).padding(.bottom, 16) }
                            .scrollIndicators(.never)
                            // fade the cut edge so it reads as "more below"
                            .mask {
                                VStack(spacing: 0) {
                                    Color.black
                                    LinearGradient(
                                        colors: [.black, .clear], startPoint: .top, endPoint: .bottom
                                    )
                                    .frame(height: 32)
                                }
                            }
                    }
                }
                .padding(.horizontal, radii.top)
                .padding(.bottom, 8)
                .transition(contentTransition)
            }
        }
        .frame(width: width, height: pill ? Self.pillSize.height : nil)
        .background(.black.opacity(pill ? 0.35 : 1))
        .clipShape(shape)
        .overlay {
            // stays lit until every waiting session is answered
            shape.stroke(waiting > 0 ? Theme.warning : .white.opacity(0.45), lineWidth: waiting > 0 ? 1.5 : 1)
                .opacity(pill ? 1 : 0)
        }
        .contentShape(shape)
        .contextMenu { Button("Quit Claude Notch") { NSApp.terminate(nil) } }
        .overlay {
            if !open {
                // opening needs a hover, which VoiceOver cannot do
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(restingLabel)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.hovered = true }
            }
        }
        .accessibilityAction(.escape) { model.hovered = false }
        .padding(.top, gap)
        .onGeometryChange(for: CGSize.self, of: \.size) { model.shapeSize = $0 }
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : open ? Theme.openSpring : Theme.closeSpring,
            value: [open, model.fullNotch, flash != nil, waiting > 0]
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var shape: NotchShape { NotchShape(top: radii.top, bottom: radii.bottom) }

    /// The row level with the menu bar. With a camera, only the ears either side of it are used.
    private var strip: some View {
        // equal ears around a fixed gap, so nothing can slide under the camera
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                Clawd(mood: Clawd.Mood(store.sessions, flash: flash))
                if let flash {
                    Text(flash.sessionName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .truncationMode(.middle)
                } else if open, !store.sessions.isEmpty {
                    Text(sessionCount)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                } else if !open, !store.sessions.isEmpty {
                    Text("\(waiting > 0 ? waiting : store.sessions.count)")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(waiting > 0 ? Theme.warning : Theme.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: metrics.notchWidth, height: 1)
            Group {
                if let flash {
                    switch flash.kind {
                    case .needsYou: Text("needs you").foregroundStyle(Theme.warning)
                    case .done: Text("done").foregroundStyle(Theme.orange)
                    case .limitHigh(let used):
                        Text("\(used)% used").foregroundStyle(used >= 90 ? Theme.danger : Theme.warning)
                    case .limitReset: Text("reset").foregroundStyle(Theme.orange)
                    }
                } else if !open {
                    HStack(spacing: 8) {
                        limit("5h", store.usage?.fiveHour)
                        limit("7d", store.usage?.sevenDay)
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                } else if waiting > 0 {
                    Text(needCount).foregroundStyle(Theme.warning)
                }
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            // without a camera to dodge, a long name may use the room
            .frame(maxWidth: flash != nil && !metrics.hasCamera ? nil : .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.horizontal, radii.top + (open ? 16 : 10))
        .frame(height: stripHeight)
    }

}

private extension Limit {
    var warning: Color? { [nil, Theme.warning, Theme.danger][level] }
}

/// Offers its child at most `height` but takes only what the child uses.
private struct Capped: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct OpenContent: View {
    @ObservedObject var store: Store

    var body: some View {
        // exists only while open, so the clock stops when the notch closes
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 0) {
                if let problem = store.problem {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .frame(width: 20)
                            .foregroundStyle(Theme.warning)
                            .accessibilityLabel("problem")
                        Text(problem).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12))
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
                usage(now: context.date)
                divider
                sessions(now: context.date)
                if !store.alerts.isEmpty {
                    divider
                    alerts(now: context.date)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
    }

    private var divider: some View {
        Theme.hairline.frame(height: 1).padding(.vertical, 12)
    }

    @ViewBuilder private func usage(now: Date) -> some View {
        if let usage = store.usage {
            HStack(alignment: .top, spacing: 24) {
                UsageColumn(
                    title: "5-hour limit", limit: usage.fiveHour,
                    reset: usage.fiveHour?.resetsAt.map {
                        $0 <= now ? "resets now" : "resets in \(span($0.timeIntervalSince(now)))"
                    })
                UsageColumn(
                    title: "weekly limit", limit: usage.sevenDay,
                    reset: usage.sevenDay?.resetsAt.map {
                        $0 <= now ? "resets now" : "resets \(weekday($0))"
                    })
            }
        } else {
            Text("limits appear once the statusline is connected (see README)")
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func sessions(now: Date) -> some View {
        if store.sessions.isEmpty {
            VStack(spacing: 4) {
                Text("all quiet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text("start claude code and it shows up here")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 0) {
                ForEach(store.sessions) { session in
                    Button {
                        Jump.to(session)
                    } label: {
                        SessionRow(session: session, age: span(now.timeIntervalSince(session.startedAt)))
                    }
                    .buttonStyle(RowStyle())
                    .accessibilityHint("opens it in the terminal")
                }
            }
            .padding(.vertical, -4)
        }
    }

    private func alerts(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("recent").accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    store.alerts = []
                } label: {
                    Text("clear")
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // text, not hit box, lines up with the right edge
                .padding(.trailing, -8)
                .accessibilityLabel("clear all alerts")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.muted)
            .padding(.top, -6)  // the taller hit box should not push the heading down
            ForEach(store.alerts) { alert in
                let age = now.timeIntervalSince(alert.date)
                HStack(spacing: 8) {
                    Text("\(Text(alert.sessionName).foregroundStyle(Theme.text)) \(summary(alert))")
                        .foregroundStyle(Theme.secondary)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(age < 60 ? "now" : "\(span(age)) ago")
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                    Button {
                        store.dismiss(alert)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.muted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // glyph, not hit box, lines up with the right edge of the rows above
                    .padding(.trailing, -8)
                    .accessibilityLabel("dismiss alert from \(alert.sessionName)")
                }
                .font(.system(size: 12))
                .lineLimit(1)
                .frame(height: 24)
            }
        }
    }

    private func summary(_ alert: Alert) -> String {
        switch alert.kind {
        case .needsYou: "needs you"
        case .done: "finished"
        case .limitHigh(let used): "reached \(used)%"
        case .limitReset: "reset"
        }
    }

    private func span(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        return switch minutes {
        case 0: "<1m"
        case ..<60: "\(minutes)m"
        case ..<1440: "\(minutes / 60)h \(minutes % 60)m"
        default: "\(minutes / 1440)d \(minutes % 1440 / 60)h"
        }
    }

    private func weekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).hour().minute()).lowercased()
    }
}

private struct UsageColumn: View {
    let title: String
    let limit: Limit?
    let reset: String?

    var body: some View {
        let used = min(max(limit?.usedPercent ?? 0, 0), 100)
        let shown = limit?.shown ?? 0
        let color = limit?.warning ?? Theme.orange
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 4)
                Text(limit == nil ? "–" : "\(shown)%")
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(limit?.warning ?? Theme.text)
            }
            Capsule().fill(Theme.track)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        if used > 0 {
                            Capsule().fill(color).frame(width: max(4, geo.size.width * used / 100))
                        }
                    }
                }
            Text(limit == nil ? "no data yet" : reset ?? "reset time unknown")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Lights up under the pointer, reaching a little past the text on every side.
private struct RowStyle: ButtonStyle {
    private final class Hover: ObservableObject { @Published var on = false }

    private struct Row: View {
        let configuration: Configuration
        @StateObject private var hover = Hover()

        var body: some View {
            configuration.label
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(configuration.isPressed ? Theme.hairline : hover.on ? Theme.rowHover : .clear)
                        .padding(.horizontal, -8)
                }
                .contentShape(Rectangle())
                .onHover { hover.on = $0 }
        }
    }

    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }
}

private struct SessionRow: View {
    let session: Session
    let age: String

    private var status: (words: String, color: Color) {
        switch session.state {
        case .working: ("working", Theme.orange)
        case .needsYou(let reason): ("needs you · \(reason)", Theme.warning)
        case .idle: ("idle", Theme.muted)
        }
    }

    private var name: some View {
        Text(session.name)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.text)
            .truncationMode(.middle)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if session.state == .idle {
                    Circle().strokeBorder(Theme.muted, lineWidth: 1.5)
                } else {
                    Circle().fill(status.color)
                }
            }
            .frame(width: 8, height: 8)
            .frame(width: 20, height: 16)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // the folder only shows when it and the whole name both fit
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            name
                            if session.folder != session.name {
                                Text(session.folder)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        name
                    }
                    Spacer(minLength: 8)
                    Text(age)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                        .accessibilityLabel("running \(age)")
                }
                .frame(height: 16)
                Text(status.words)
                    .font(.system(size: 11))
                    .foregroundStyle(status.color)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

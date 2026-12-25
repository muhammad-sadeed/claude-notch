import SwiftUI

/// Clawd, Claude Code's mascot, on the 16x10 pixel grid of its terminal art.
struct ClawdPose: Equatable {
    enum Eyes { case open, left, right, blink, happy }

    var eyes = Eyes.open
    var leftArm = 4, rightArm = 4  // top pixel row: 1 is raised, 4 at rest
    var lift = 0, shift = 0
    var tuckedLegs: Set<Int> = []
    var snore: Int?  // row of the floating z

    static let frame = 0.2  // seconds per tick
    static let routine = 20  // ticks before a working Clawd moves on to the next one

    static func at(_ tick: Int, _ mood: Clawd.Mood) -> ClawdPose {
        var p = ClawdPose()
        let beat = tick % 4
        switch mood {
        case .idle:
            p.eyes = .blink
            let breath = tick / 5 % 4
            if breath > 0 { p.snore = 3 - breath }  // rises 2, 1, 0
        case .needsYou:
            p.lift = [0, 2, 0, 0][beat]
            p.leftArm = beat < 2 ? 1 : 4
            p.rightArm = tick % 2 == 0 ? 1 : 2
        case .done:
            p.eyes = .happy
            p.lift = [0, 1, 2, 1][beat]
            p.leftArm = beat == 0 ? 4 : 1
            p.rightArm = p.leftArm
        case .working:
            switch tick / routine % 5 {
            case 0:  // hop
                p.lift = [0, 1, 2, 1][beat]
                if beat == 2 { (p.leftArm, p.rightArm) = (2, 2) }
            case 1:  // scuttle
                p.shift = [-1, 0, 1, 0][beat]
                p.tuckedLegs = tick % 2 == 0 ? [0, 2] : [1, 3]
                p.eyes = beat < 2 ? .right : .left
            case 2:  // type
                (p.leftArm, p.rightArm) = tick % 2 == 0 ? (3, 5) : (5, 3)
            case 3:  // dance
                p.shift = beat < 2 ? -1 : 1
                (p.leftArm, p.rightArm) = beat < 2 ? (1, 5) : (5, 1)
                p.lift = tick % 2
                p.eyes = .happy
            default:  // look around
                p.eyes = [.left, .left, .open, .right, .right][tick % routine / 4]
            }
            if p.eyes == .open, tick % 13 == 0 { p.eyes = .blink }
        }
        return p
    }
}

/// Fill with even-odd: the eyes are holes.
struct ClawdShape: Shape {
    /// The figure plus room to jump, step sideways and snore.
    static let grid = CGSize(width: 20, height: 12)
    let pose: ClawdPose

    func path(in r: CGRect) -> Path {
        var pixels = [
            CGRect(x: 2, y: 0, width: 12, height: 8),
            CGRect(x: 0, y: pose.leftArm, width: 2, height: 2),
            CGRect(x: 14, y: pose.rightArm, width: 2, height: 2),
        ]
        for (i, x) in [3, 5, 10, 12].enumerated() {
            pixels.append(CGRect(x: x, y: 8, width: 1, height: pose.tuckedLegs.contains(i) ? 1 : 2))
        }
        for x in [4, 11] {
            switch pose.eyes {
            case .open: pixels.append(CGRect(x: x, y: 2, width: 1, height: 2))
            case .left: pixels.append(CGRect(x: x - 1, y: 2, width: 1, height: 2))
            case .right: pixels.append(CGRect(x: x + 1, y: 2, width: 1, height: 2))
            case .blink: pixels.append(CGRect(x: x - 1, y: 3, width: 3, height: 1))
            case .happy:
                pixels += [
                    CGRect(x: x - 1, y: 3, width: 1, height: 1), CGRect(x: x, y: 2, width: 1, height: 1),
                    CGRect(x: x + 1, y: 3, width: 1, height: 1),
                ]
            }
        }
        var p = Path()
        p.addRects(pixels.map { $0.offsetBy(dx: CGFloat(1 + pose.shift), dy: CGFloat(2 - pose.lift)) })
        if let y = pose.snore {
            p.addRects([
                CGRect(x: 16, y: y, width: 4, height: 1), CGRect(x: 18, y: y + 1, width: 1, height: 1),
                CGRect(x: 17, y: y + 2, width: 1, height: 1), CGRect(x: 16, y: y + 3, width: 4, height: 1),
            ])
        }
        return p.applying(
            CGAffineTransform(translationX: r.minX, y: r.minY)
                .scaledBy(x: r.width / Self.grid.width, y: r.height / Self.grid.height))
    }
}

struct Clawd: View {
    enum Mood {
        case idle, working, needsYou, done

        init(_ sessions: [Session], flash: Alert?) {
            switch flash?.kind {
            case .done, .limitReset:
                self = .done
                return
            case .limitHigh:
                self = .needsYou
                return
            case .needsYou, nil: break
            }
            if sessions.contains(where: { if case .needsYou = $0.state { true } else { false } }) {
                self = .needsYou
            } else {
                self = sessions.contains { $0.state == .working } ? .working : .idle
            }
        }
    }

    static let pixel: CGFloat = 1.5  // stays sharp on Retina

    let mood: Mood
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ClawdLayer(mood: mood, still: reduceMotion)
            .frame(width: ClawdShape.grid.width * Self.pixel, height: ClawdShape.grid.height * Self.pixel)
            // the spare room around him overflows, so he lines up as if he were 16x10
            .padding(EdgeInsets(top: -2, leading: -1, bottom: 0, trailing: -3) * Self.pixel)
            .accessibilityElement()
            .accessibilityLabel(label)
    }

    private var label: String {
        switch mood {
        case .idle: "claude is idle"
        case .working: "claude is working"
        case .needsYou: "claude needs you"
        case .done: "claude is done"
        }
    }

    static func bitmap(_ pose: ClawdPose) -> CGImage? {
        let scale = pixel * 2  // Retina
        let size = CGSize(width: ClawdShape.grid.width * scale, height: ClawdShape.grid.height * scale)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.addPath(ClawdShape(pose: pose).path(in: CGRect(origin: .zero, size: size)).cgPath)
        context.setFillColor(NSColor(Theme.orange).cgColor)
        context.fillPath(using: .evenOdd)
        return context.makeImage()
    }

    static func menuBarIcon(_ pose: ClawdPose) -> NSImage? {
        // the snoring room on the right is cut off, which keeps him centred
        let size = CGSize(width: 18 * pixel, height: ClawdShape.grid.height * pixel)
        let crop = CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2)
        guard let bitmap = bitmap(pose)?.cropping(to: crop) else { return nil }
        let image = NSImage(cgImage: bitmap, size: size)
        image.accessibilityDescription = "Claude Notch"
        return image
    }
}

/// Loops pre-drawn frames in Core Animation. A SwiftUI timeline would redraw the whole notch for each one.
private struct ClawdLayer: NSViewRepresentable {
    let mood: Clawd.Mood
    let still: Bool

    final class LayerView: NSView {
        var playing: ClawdLayer?
        // leave hovers and right-clicks to the notch
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> LayerView {
        let view = LayerView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: LayerView, context: Context) {
        guard view.playing?.mood != mood || view.playing?.still != still, let layer = view.layer else { return }
        view.playing = self
        layer.contents = Clawd.bitmap(.still(mood))
        layer.removeAnimation(forKey: "clawd")
        guard !still else { return }
        let ticks = 0..<5 * ClawdPose.routine
        let loop = CAKeyframeAnimation(keyPath: "contents")
        loop.values = ticks.compactMap { Clawd.bitmap(.at($0, mood)) }
        loop.calculationMode = .discrete
        loop.duration = Double(ticks.count) * ClawdPose.frame
        loop.repeatCount = .infinity
        loop.isRemovedOnCompletion = false
        layer.add(loop, forKey: "clawd")
    }
}

extension ClawdPose {
    /// For Reduce Motion, and the menu bar while idle.
    static func still(_ mood: Clawd.Mood) -> ClawdPose {
        switch mood {
        case .idle: ClawdPose(eyes: .blink)
        case .working: ClawdPose()
        case .needsYou: ClawdPose(leftArm: 1, rightArm: 1)
        case .done: ClawdPose(eyes: .happy, leftArm: 1, rightArm: 1)
        }
    }
}

private func * (insets: EdgeInsets, k: CGFloat) -> EdgeInsets {
    EdgeInsets(
        top: insets.top * k, leading: insets.leading * k, bottom: insets.bottom * k, trailing: insets.trailing * k)
}

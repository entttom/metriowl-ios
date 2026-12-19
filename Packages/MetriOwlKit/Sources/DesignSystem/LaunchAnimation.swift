import SwiftUI

// The launch animation (Contract/design/README.md, "Startanimation"; spec mobile/app-experience, "Startanimation"):
// the owl of the launch screen opens its eyes, and its eye rings become the two rings of "Today". It only covers the
// screen; "Today" loads underneath at the same time, so the animation never delays the content.

/// How the app appears after a cold start.
public enum LaunchStyle: String, Sendable {
    /// The owl opens its eyes; its eye rings move to the rings of "Today" (or the start screen follows).
    case full
    /// Reduce Motion: a cross-fade of 250 ms from the launch screen.
    case fade
    /// No animation: back from the background, opened by a notification or widget, or the app lock is on.
    case none

    public static func decide(reduceMotion: Bool, opensDestination: Bool, locked: Bool) -> LaunchStyle {
        if opensDestination || locked { return .none }
        return reduceMotion ? .fade : .full
    }
}

/// Collects where the rings of "Today" stand while the launch animation runs: `Ring(launchSlot:)` reports its circle
/// in global coordinates (slot 0 is the left eye, slot 1 the right). An environment value rather than a preference,
/// because preferences do not cross the tab view.
public struct LaunchRingReporter {
    let update: @MainActor (Int, CGRect?, Double?) -> Void

    /// - Parameter update: slot, circle (`nil`: unchanged) and value of a ring.
    public init(update: @escaping @MainActor (Int, CGRect?, Double?) -> Void) {
        self.update = update
    }

    @MainActor func report(_ slot: Int, circle: CGRect?, fraction: Double?) {
        update(slot, circle, fraction)
    }
}

extension EnvironmentValues {
    @Entry public var launchRingReporter: LaunchRingReporter?
}

/// One frame of the animation, worked out from the time since launch (pure, so the timing is testable).
public struct LaunchFrame: Equatable, Sendable {
    /// Where a ring ends: the square of the circle of a ring of "Today" and its value.
    public struct Target: Equatable, Sendable {
        public var circle: CGRect
        public var fraction: Double?

        public init(circle: CGRect, fraction: Double?) {
            self.circle = circle
            self.fraction = fraction
        }
    }

    public struct Eye: Equatable, Sendable {
        /// The square the eye (later the ring) fills.
        public var circle: CGRect
        /// 0: closed (flat pupil), 1: open.
        public var openness: CGFloat
        /// 0: a filled brand circle, 1: a ring in the accent colour.
        public var ring: CGFloat
        /// 0: the ring has the accent colour, 1: it has become the track of the ring of "Today".
        public var track: CGFloat
        /// The progress drawn on the ring.
        public var progress: Double?
    }

    public static let total: TimeInterval = 1.0
    public static let fadeTotal: TimeInterval = 0.25
    /// Without rings to move to (signed out, nothing loaded yet) the owl only opens its eyes and fades.
    public static let eyesOnlyTotal: TimeInterval = 0.6
    /// The tile of the launch screen, in points.
    public static let tileSide: CGFloat = 152

    /// Opacity of the tile, the body, the beak and the pupils.
    public var owl: Double
    /// Opacity of the page background that hides "Today" until the rings have arrived.
    public var cover: Double
    public var eyes: [Eye]
    public var finished: Bool

    /// - Parameters:
    ///   - time: seconds since launch.
    ///   - bounds: the whole screen; the tile stands in its middle like the image of the launch screen.
    ///   - targets: the two rings of "Today" in the same coordinates, or empty.
    public init(style: LaunchStyle, time: TimeInterval, bounds: CGRect, targets: [Target]) {
        let tile = CGRect(
            x: bounds.midX - Self.tileSide / 2, y: bounds.midY - Self.tileSide / 2, width: Self.tileSide,
            height: Self.tileSide)
        let scale = Self.tileSide / OwlGeometry.grid
        let eyeCircles = OwlGeometry.eyeCenters.map { center in
            CGRect(
                x: tile.minX + (center.x - OwlGeometry.eyeRadius) * scale,
                y: tile.minY + (center.y - OwlGeometry.eyeRadius) * scale,
                width: 2 * OwlGeometry.eyeRadius * scale, height: 2 * OwlGeometry.eyeRadius * scale)
        }
        // Rings below the fold (many tasks on a small phone) cannot be flown to: then the owl only opens its eyes.
        let targets = targets.count == 2 && targets.allSatisfy { bounds.contains($0.circle) } ? targets : []
        switch style {
        case .none:
            owl = 0
            cover = 0
            eyes = []
            finished = true
        case .fade:
            let fade = 1 - Self.phase(time, from: 0, to: Self.fadeTotal)
            owl = fade
            cover = fade
            eyes = eyeCircles.map { Eye(circle: $0, openness: 0, ring: 0, track: 0, progress: nil) }
            finished = time >= Self.fadeTotal
        case .full where targets.count < 2:
            let open = Self.easeOut(Self.phase(time, from: 0, to: 0.2))
            let fade = 1 - Self.phase(time, from: 0.35, to: Self.eyesOnlyTotal)
            owl = fade
            cover = fade
            eyes = eyeCircles.map { Eye(circle: $0, openness: open, ring: 0, track: 0, progress: nil) }
            finished = time >= Self.eyesOnlyTotal
        case .full:
            let open = Self.easeOut(Self.phase(time, from: 0, to: 0.2))
            let ring = Self.phase(time, from: 0.35, to: 0.55)
            let move = Self.easeInOut(Self.phase(time, from: 0.35, to: 0.9))
            owl = 1 - ring
            cover = 1 - Self.phase(time, from: 0.9, to: Self.total)
            eyes = zip(eyeCircles, targets).map { start, target in
                Eye(
                    circle: Self.mix(start, target.circle, move), openness: open, ring: ring, track: move,
                    progress: target.fraction.map { $0 * move })
            }
            finished = time >= Self.total
        }
    }

    /// 0 before `from`, 1 after `to`, linear in between.
    static func phase(_ time: TimeInterval, from: TimeInterval, to: TimeInterval) -> Double {
        min(max((time - from) / (to - from), 0), 1)
    }

    static func easeOut(_ x: Double) -> CGFloat { CGFloat(1 - (1 - x) * (1 - x)) }

    static func easeInOut(_ x: Double) -> CGFloat { CGFloat(x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2) }

    static func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(
            x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
            width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }
}

/// The time of the animation: it only advances by the frames actually drawn, so a busy main thread at launch pauses
/// the animation instead of skipping it. The rings it flies to are fixed when the eyes start to turn into rings.
public struct LaunchClock: Sendable {
    /// The longest step between two frames.
    public static let maxStep: TimeInterval = 1.0 / 30
    public static let fixTargetsAt: TimeInterval = 0.35

    public private(set) var elapsed: TimeInterval = 0
    private var last: Date?
    public private(set) var fixedTargets: [LaunchFrame.Target]?

    public init() {}

    public mutating func advance(to date: Date, targets: [LaunchFrame.Target]) -> [LaunchFrame.Target] {
        if let last { elapsed += min(max(date.timeIntervalSince(last), 0), Self.maxStep) }
        last = date
        if let fixedTargets { return fixedTargets }
        if elapsed >= Self.fixTargetsAt { fixedTargets = targets }
        return targets
    }
}

/// Keeps the clock between frames without invalidating the view.
@MainActor final class LaunchClockBox {
    var clock = LaunchClock()
}

/// Draws the animation over the whole screen and reports when it is done.
public struct LaunchAnimationView: View {
    let style: LaunchStyle
    let targets: [LaunchFrame.Target]
    let finish: () -> Void
    @State private var box = LaunchClockBox()

    public init(style: LaunchStyle, targets: [LaunchFrame.Target], finish: @escaping () -> Void) {
        self.style = style
        self.targets = targets
        self.finish = finish
    }

    public var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { context in
                let targets = box.clock.advance(to: context.date, targets: targets)
                let frame = LaunchFrame(
                    style: style, time: box.clock.elapsed, bounds: CGRect(origin: .zero, size: proxy.size),
                    targets: targets)
                draw(frame)
                    .onChange(of: frame.finished, initial: true) { _, finished in
                        if finished { finish() }
                    }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    @ViewBuilder private func draw(_ frame: LaunchFrame) -> some View {
        let scale = LaunchFrame.tileSide / OwlGeometry.grid
        ZStack(alignment: .topLeading) {
            Palette.background.opacity(frame.cover)
            GeometryReader { proxy in
                let tile = CGRect(
                    x: proxy.size.width / 2 - LaunchFrame.tileSide / 2,
                    y: proxy.size.height / 2 - LaunchFrame.tileSide / 2, width: LaunchFrame.tileSide,
                    height: LaunchFrame.tileSide)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: OwlGeometry.tileCornerRadius * scale, style: .continuous)
                        .fill(Palette.brand)
                        .frame(width: tile.width, height: tile.height)
                    OwlBody().fill(Color.white).frame(width: tile.width, height: tile.height)
                    OwlBeak().fill(Palette.brand).frame(width: tile.width, height: tile.height)
                }
                .offset(x: tile.minX, y: tile.minY)
                .opacity(frame.owl)
                ForEach(Array(frame.eyes.enumerated()), id: \.offset) { index, eye in
                    eyeView(eye, frame: frame, pupil: OwlGeometry.pupilCenters[index], tile: tile, scale: scale)
                }
            }
        }
    }

    @ViewBuilder private func eyeView(
        _ eye: LaunchFrame.Eye, frame: LaunchFrame, pupil: CGPoint, tile: CGRect, scale: CGFloat
    ) -> some View {
        let line = eye.circle.width * 0.12
        ZStack {
            Circle().fill(Palette.brand).opacity(min(Double(1 - eye.ring), frame.owl))
            Group {
                Circle().inset(by: line / 2).stroke(Palette.accent, lineWidth: line).opacity(Double(1 - eye.track))
                Circle().inset(by: line / 2).stroke(Palette.accentSoft, lineWidth: line).opacity(Double(eye.track))
                if let progress = eye.progress {
                    Circle()
                        .inset(by: line / 2)
                        .trim(from: 0, to: min(max(progress, 0), 1))
                        .stroke(
                            progress >= 1 ? Palette.success : Palette.accent,
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .opacity(Double(eye.ring))
        }
        .frame(width: eye.circle.width, height: eye.circle.height)
        .offset(x: eye.circle.minX, y: eye.circle.minY)
        // The pupil belongs to the owl: it opens with the eye and leaves with the tile.
        let openness = eye.openness
        let height = 2 * (OwlGeometry.closedPupilRadiusY + (OwlGeometry.pupilRadius - OwlGeometry.closedPupilRadiusY) * openness)
        let centerY = OwlGeometry.closedPupilCenterY + (pupil.y - OwlGeometry.closedPupilCenterY) * openness
        Ellipse()
            .fill(Color.white)
            .frame(width: 2 * OwlGeometry.pupilRadius * scale, height: height * scale)
            .offset(
                x: tile.minX + (pupil.x - OwlGeometry.pupilRadius) * scale,
                y: tile.minY + centerY * scale - height * scale / 2)
            .opacity(frame.owl)
    }
}

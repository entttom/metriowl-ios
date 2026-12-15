import SwiftUI

/// The parts of the owl from `Contract/design/owl.svg` (512 × 512 grid), drawn as SwiftUI shapes so the launch
/// animation can move them one by one.
public enum OwlGeometry {
    public static let grid: CGFloat = 512
    public static let eyeRadius: CGFloat = 60
    public static let eyeCenters = [CGPoint(x: 190, y: 274), CGPoint(x: 322, y: 274)]
    public static let pupilRadius: CGFloat = 23
    /// Open pupils (`cy` 266); closed they are flat ellipses at `cy` 270 with `ry` 4.
    public static let pupilCenters = [CGPoint(x: 198, y: 266), CGPoint(x: 330, y: 266)]
    public static let closedPupilCenterY: CGFloat = 270
    public static let closedPupilRadiusY: CGFloat = 4
    public static let tileCornerRadius: CGFloat = 112
}

/// The white body of the owl.
public struct OwlBody: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let s = rect.width / OwlGeometry.grid
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(108, 92))
        path.addQuadCurve(to: p(214, 168), control: p(170, 150))
        path.addLine(to: p(256, 212))
        path.addLine(to: p(298, 168))
        path.addQuadCurve(to: p(404, 92), control: p(342, 150))
        path.addQuadCurve(to: p(400, 230), control: p(398, 160))
        path.addLine(to: p(400, 300))
        path.addQuadCurve(to: p(256, 428), control: p(400, 428))
        path.addQuadCurve(to: p(112, 300), control: p(112, 428))
        path.addLine(to: p(112, 230))
        path.addQuadCurve(to: p(108, 92), control: p(114, 160))
        path.closeSubpath()
        return path
    }
}

/// The beak of the owl.
public struct OwlBeak: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let s = rect.width / OwlGeometry.grid
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 234 * s, y: rect.minY + 334 * s))
        path.addLine(to: CGPoint(x: rect.minX + 256 * s, y: rect.minY + 374 * s))
        path.addLine(to: CGPoint(x: rect.minX + 278 * s, y: rect.minY + 334 * s))
        path.closeSubpath()
        return path
    }
}

/// The owl on its blue tile, eyes open or closed. Used for empty states and as the first frame of the launch.
public struct OwlView: View {
    var eyesOpen: Bool
    var showsTile: Bool

    public init(eyesOpen: Bool = true, showsTile: Bool = true) {
        self.eyesOpen = eyesOpen
        self.showsTile = showsTile
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let s = side / OwlGeometry.grid
            ZStack(alignment: .topLeading) {
                if showsTile {
                    RoundedRectangle(cornerRadius: OwlGeometry.tileCornerRadius * s, style: .continuous)
                        .fill(Palette.brand)
                }
                OwlBody().fill(showsTile ? Color.white : Palette.accent)
                ForEach(0..<2, id: \.self) { index in
                    let eye = OwlGeometry.eyeCenters[index]
                    Circle()
                        .fill(Palette.brand)
                        .frame(width: 2 * OwlGeometry.eyeRadius * s, height: 2 * OwlGeometry.eyeRadius * s)
                        .position(x: eye.x * s, y: eye.y * s)
                    let pupil = OwlGeometry.pupilCenters[index]
                    Ellipse()
                        .fill(Color.white)
                        .frame(
                            width: 2 * OwlGeometry.pupilRadius * s,
                            height: 2 * (eyesOpen ? OwlGeometry.pupilRadius : OwlGeometry.closedPupilRadiusY) * s)
                        .position(x: pupil.x * s, y: (eyesOpen ? pupil.y : OwlGeometry.closedPupilCenterY) * s)
                }
                OwlBeak().fill(Palette.brand)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

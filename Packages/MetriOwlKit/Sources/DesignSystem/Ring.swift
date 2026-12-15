import Strings
import SwiftUI

/// A ratio as a ring (Contract/design/README.md, "Ringe"): track in `accentSoft`, progress in `accent` from twelve
/// o'clock clockwise with round ends, a full `success` circle at 100 % or more. The value always stands in the middle
/// as digits, so the ring never carries information by colour alone.
public struct Ring<Center: View>: View {
    var fraction: Double?
    var center: Center

    /// - Parameter fraction: 0…1 (or more); `nil` draws only the track and a dash in the middle.
    public init(fraction: Double?, @ViewBuilder center: () -> Center) {
        self.fraction = fraction
        self.center = center()
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side * 0.12
            ZStack {
                Circle()
                    .inset(by: line / 2)
                    .stroke(Palette.accentSoft, lineWidth: line)
                if let fraction {
                    Circle()
                        .inset(by: line / 2)
                        .trim(from: 0, to: min(max(fraction, 0), 1))
                        .stroke(
                            fraction >= 1 ? Palette.success : Palette.accent,
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                center
                    .padding(line * 1.2)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The usual content of a ring: the value in fixed-width digits and a small unit below.
public struct RingValue: View {
    var value: String?
    var unit: String?

    public init(_ value: String?, unit: String? = nil) {
        self.value = value
        self.unit = unit
    }

    public var body: some View {
        VStack(spacing: 0) {
            Text(value ?? "–")
                .font(.title.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
            if let unit {
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

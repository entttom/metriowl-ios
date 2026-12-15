import Charts
import SwiftUI

/// A small trend curve without axes (design.md, decision 12: "Kurven für Verläufe"). Gaps stay gaps.
public struct TrendLine: View {
    let points: [(String, Double?)]
    let color: Color

    public init(points: [(String, Double?)], color: Color = Palette.accent) {
        self.points = points
        self.color = color
    }

    public var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                if let value = point.1 {
                    LineMark(x: .value("Day", point.0), y: .value("Value", value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}

/// One to five stars, readable as "4 stars".
public struct Stars: View {
    let rating: Int

    public init(_ rating: Int) {
        self.rating = rating
    }

    public var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: index <= rating ? "star.fill" : "star")
                    .font(.caption2)
                    .foregroundStyle(index <= rating ? Palette.star : Palette.lineStrong)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(StarsLabel.text(rating)))
    }
}

import Strings

public enum StarsLabel {
    public static func text(_ rating: Int) -> String {
        rating == 1 ? L("1 star") : L("%lld stars", rating)
    }
}

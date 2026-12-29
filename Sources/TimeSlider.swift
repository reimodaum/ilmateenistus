import SwiftUI

/// Hour slider that snaps to a target hour (the current time) when dragged close to it,
/// similar to windows docking onto screen edges.
struct TimeSlider: View {
    @Binding var hourIndex: Int
    let count: Int
    let snapTarget: Int?
    let dayStarts: [Int]
    let accessibilityValue: String
    var onDragStarted: () -> Void = {}

    @State private var isDragging = false
    @State private var isSnapped = false

    private static let thumbSize: CGFloat = 28
    private static let snapDistance: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let track = Track(width: geometry.size.width, thumbSize: Self.thumbSize, count: count)
            let midY = geometry.size.height / 2

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 4)
                Capsule()
                    .fill(.tint)
                    .frame(width: track.x(for: hourIndex), height: 4)

                ForEach(dayStarts, id: \.self) { hour in
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 1.5, height: 10)
                        .position(x: track.x(for: hour), y: midY)
                }

                if let snapTarget {
                    Capsule()
                        .fill(.orange)
                        .frame(width: 3, height: 18)
                        .position(x: track.x(for: snapTarget), y: midY)
                }

                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .overlay {
                        if isSnapped {
                            Circle().strokeBorder(.orange, lineWidth: 2)
                        }
                    }
                    .frame(width: Self.thumbSize, height: Self.thumbSize)
                    .scaleEffect(isDragging ? 1.15 : 1)
                    .position(x: track.x(for: hourIndex), y: midY)
                    .animation(.snappy(duration: 0.15), value: isDragging)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            onDragStarted()
                        }
                        let hour = Self.hour(
                            forFraction: track.fraction(at: gesture.location.x),
                            count: count,
                            snapTarget: snapTarget,
                            snapRadius: track.hours(forDistance: Self.snapDistance)
                        )
                        isSnapped = hour == snapTarget
                        if hour != hourIndex {
                            hourIndex = hour
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        isSnapped = false
                    }
            )
        }
        .frame(height: Self.thumbSize)
        .sensoryFeedback(.impact(weight: .medium), trigger: isSnapped) { _, snapped in snapped }
        .accessibilityElement()
        .accessibilityLabel(Text("Forecast time"))
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hourIndex = min(hourIndex + 1, count - 1)
            case .decrement: hourIndex = max(hourIndex - 1, 0)
            @unknown default: break
            }
        }
    }

    /// Maps a position on the track (0...1) to an hour; positions within `snapRadius` hours of
    /// `snapTarget` stick to it.
    static func hour(forFraction fraction: Double, count: Int, snapTarget: Int?, snapRadius: Double) -> Int {
        let last = Double(max(count - 1, 0))
        let raw = min(max(fraction, 0), 1) * last
        if let snapTarget, abs(raw - Double(snapTarget)) <= snapRadius {
            return snapTarget
        }
        return Int(raw.rounded())
    }

    private struct Track {
        let width: CGFloat
        let thumbSize: CGFloat
        let count: Int

        private var usableWidth: CGFloat { max(width - thumbSize, 1) }
        private var lastIndex: CGFloat { CGFloat(max(count - 1, 1)) }

        func x(for hour: Int) -> CGFloat {
            thumbSize / 2 + usableWidth * CGFloat(hour) / lastIndex
        }

        func fraction(at x: CGFloat) -> Double {
            Double((x - thumbSize / 2) / usableWidth)
        }

        func hours(forDistance distance: CGFloat) -> Double {
            Double(distance / usableWidth * lastIndex)
        }
    }
}

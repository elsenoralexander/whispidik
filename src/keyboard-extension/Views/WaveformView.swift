import SwiftUI

// MARK: - WaveformView

/// Real-time audio waveform built from animated vertical bars.
///
/// Usage:
/// ```swift
/// WaveformView(audioLevel: captureEngine.rmsLevel)
/// ```
///
/// The view draws `barCount` bars whose heights react to `audioLevel` via a
/// spring animation. Bars farthest from the centre receive a dampened version
/// of the signal to create a natural, symmetric spread.
struct WaveformView: View {

    // MARK: Configuration

    private enum Config {
        static let barCount: Int = 21          // Odd so there is a true centre bar
        static let minBarHeightRatio: CGFloat = 0.08
        static let maxBarHeightRatio: CGFloat = 0.85
        static let barWidthRatio: CGFloat = 0.55  // Bar width / (bar + gap)
        static let cornerRadius: CGFloat = 3
        static let activeColor = Color(red: 0.95, green: 0.35, blue: 0.35)
        static let idleColor   = Color.white.opacity(0.22)
    }

    // MARK: Input

    /// Instantaneous RMS audio level in [0, 1].
    var audioLevel: Float

    // MARK: State

    @State private var heights: [CGFloat]

    // MARK: Init

    init(audioLevel: Float) {
        self.audioLevel = audioLevel
        _heights = State(
            initialValue: Array(
                repeating: Config.minBarHeightRatio,
                count: Config.barCount
            )
        )
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: barSpacing(in: geo.size.width)) {
                ForEach(0..<Config.barCount, id: \.self) { index in
                    RoundedRectangle(cornerRadius: Config.cornerRadius)
                        .fill(barColor(index: index))
                        .frame(
                            width: barWidth(in: geo.size.width),
                            height: max(
                                Config.minBarHeightRatio * geo.size.height,
                                heights[index] * geo.size.height
                            )
                        )
                        .animation(
                            .spring(
                                response: 0.18,
                                dampingFraction: 0.55,
                                blendDuration: 0.05
                            ),
                            value: heights[index]
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: audioLevel) { _, newLevel in
            updateHeights(for: newLevel)
        }
    }

    // MARK: Private – Layout helpers

    private func barWidth(in totalWidth: CGFloat) -> CGFloat {
        let count = CGFloat(Config.barCount)
        return (totalWidth / count) * Config.barWidthRatio
    }

    private func barSpacing(in totalWidth: CGFloat) -> CGFloat {
        let count = CGFloat(Config.barCount)
        return (totalWidth / count) * (1 - Config.barWidthRatio)
    }

    private func barColor(index: Int) -> Color {
        audioLevel > 0.02 ? Config.activeColor : Config.idleColor
    }

    // MARK: Private – Animation

    /// Distributes the signal across bars using a Gaussian-like envelope so that
    /// the centre bar reacts most strongly and outer bars are dampened.
    private func updateHeights(for level: Float) {
        let centre = Config.barCount / 2
        let sigma: Double = Double(Config.barCount) / 5.5

        for i in 0..<Config.barCount {
            let distance = Double(abs(i - centre))
            let envelope = exp(-(distance * distance) / (2 * sigma * sigma))

            // Add a small random jitter so adjacent bars don't move in lockstep.
            let jitter = Double.random(in: -0.08...0.08)
            let raw = Double(level) * envelope + jitter * Double(level)
            let clamped = max(Double(Config.minBarHeightRatio),
                              min(Double(Config.maxBarHeightRatio), raw))
            heights[i] = CGFloat(clamped)
        }
    }
}

// MARK: - Preview

#if DEBUG
struct WaveformView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PreviewWrapper(level: 0)
                .previewDisplayName("Silent")

            PreviewWrapper(level: 0.45)
                .previewDisplayName("Medium")

            PreviewWrapper(level: 0.9)
                .previewDisplayName("Loud")
        }
        .frame(height: 60)
        .background(Color(red: 0.17, green: 0.17, blue: 0.18))
    }

    private struct PreviewWrapper: View {
        let level: Float
        var body: some View {
            WaveformView(audioLevel: level)
                .padding(.horizontal)
        }
    }
}
#endif

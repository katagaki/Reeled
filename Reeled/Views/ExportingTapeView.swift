import SwiftUI

struct ExportingTapeView: View {
    let progress: Double

    @State private var reelRotation: Double = 0

    private var exportDateString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: Date())
    }

    /// Left reel starts full, right reel starts empty.
    private var leftFill: CGFloat {
        CGFloat(0.85 - 0.55 * progress)
    }
    private var rightFill: CGFloat {
        CGFloat(0.3 + 0.55 * progress)
    }

    var body: some View {
        CassetteView(
            label: Text(exportDateString),
            leftFill: leftFill,
            rightFill: rightFill,
            reelRotation: reelRotation
        )
        .onAppear {
            withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                reelRotation = 360
            }
        }
    }
}

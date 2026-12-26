import SwiftUI

struct EmptyStateView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 32) {
            CassetteView(label: Text("WELCOME TO REELED"), leftFill: 0.85, rightFill: 0.4)

            Link(destination: URL(string: "https://github.com/katagaki/Reeled")!) {
                Label("katagaki/Reeled", systemImage: "chevron.left.forwardslash.chevron.right")
                    .foregroundStyle(theme.emptyStateText.opacity(0.6))
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}

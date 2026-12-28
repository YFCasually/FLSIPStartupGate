import SwiftUI

struct IPDashboard: View {
    @State private var count = 0

    var body: some View {
        VStack(spacing: 16) {
            Text("SwiftUI 业务首页")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Button("点击次数 \(count)") { count += 1 }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}

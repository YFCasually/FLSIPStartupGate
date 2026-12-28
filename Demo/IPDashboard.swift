import IPMonitoring
import SwiftUI

struct IPDashboard: View {
    let monitor: PublicIPMonitor

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    AddressCard(
                        address: monitor.address,
                        status: monitor.status,
                        checkedAt: monitor.lastCheckedAt
                    )

                    Button(action: monitor.refresh) {
                        Label("立即查询", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!monitor.canRefresh || monitor.status == .checking)

                    ChangeDetails(change: monitor.lastChange)
                }
                .frame(maxWidth: 560)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("IPMonitoring")
            .tint(.indigo)
        }
    }
}

private struct AddressCard: View {
    let address: PublicIPAddress?
    let status: PublicIPMonitor.Status
    let checkedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("公网 IP")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Text(address?.description ?? "—")
                .font(.system(.title, design: .monospaced, weight: .semibold))
                .textSelection(.enabled)
                .accessibilityIdentifier("publicIPAddress")

            statusLabel
                .font(.subheadline.weight(.medium))

            if let checkedAt {
                Text("上次成功查询 \(checkedAt, format: .dateTime.month().day().hour().minute().second())")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if case .failed(let message) = status {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 24))
    }

    @ViewBuilder private var statusLabel: some View {
        switch status {
        case .stopped:
            Label("监听已暂停", systemImage: "pause.circle")
        case .waitingForNetwork:
            Label("等待网络状态", systemImage: "network")
        case .offline:
            Label("网络不可用", systemImage: "wifi.slash")
        case .checking:
            HStack(spacing: 8) {
                ProgressView()
                Text("正在查询")
            }
        case .current:
            Label("监听中", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.indigo)
        case .failed:
            Label("查询失败", systemImage: "exclamationmark.circle")
        }
    }
}

private struct ChangeDetails: View {
    let change: IPChange?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近一次变化")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if let change {
                LabeledContent("此前", value: change.previous.description)
                LabeledContent("当前", value: change.current.description)
                Text(change.observedAt, format: .dateTime.month().day().hour().minute().second())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("尚未检测到公网 IP 变化")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
    }
}

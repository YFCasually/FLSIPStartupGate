#if os(iOS)
import Combine
import UIKit

final class IPFloatingWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let controller = rootViewController as? IPFloatingViewController,
              controller.containsControl(at: convert(point, to: controller.view)) else { return nil }
        return super.hitTest(point, with: event)
    }
}

final class IPFloatingViewController: UIViewController {
    private let gate: IPStartupGate
    private let toggle = UIButton(type: .system)
    private let panel = UIScrollView()
    private let refresh = UIButton(type: .system)
    private let addressLabel = UILabel()
    private let checkedLabel = UILabel()
    private let lookupLabel = UILabel()
    private let reportLabel = UILabel()
    private var observations = Set<AnyCancellable>()

    init(gate: IPStartupGate) {
        self.gate = gate
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Use init(gate:)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        var toggleStyle = UIButton.Configuration.filled()
        toggleStyle.title = "IP"
        toggleStyle.cornerStyle = .capsule
        toggle.configuration = toggleStyle
        toggle.accessibilityLabel = "公网 IPv4"
        toggle.accessibilityIdentifier = "flsIPFloatingToggle"
        toggle.addAction(UIAction { [weak self] _ in self?.togglePanel() }, for: .touchUpInside)

        var refreshStyle = UIButton.Configuration.tinted()
        refreshStyle.title = "重新获取并上报"
        refreshStyle.titleLineBreakMode = .byWordWrapping
        refresh.configuration = refreshStyle
        refresh.accessibilityIdentifier = "flsIPFloatingRefresh"
        refresh.addAction(UIAction { [weak self] _ in self?.gate.refreshAndReport() }, for: .touchUpInside)

        let title = UILabel()
        title.text = "公网 IPv4"
        title.font = .preferredFont(forTextStyle: .headline)
        title.accessibilityTraits.insert(.header)
        addressLabel.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title2).pointSize, weight: .semibold)
        addressLabel.accessibilityIdentifier = "flsIPFloatingAddress"
        for label in [checkedLabel, lookupLabel, reportLabel] {
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = .secondaryLabel
        }
        for label in [title, addressLabel, checkedLabel, lookupLabel, reportLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }

        let content = UIStackView(arrangedSubviews: [title, addressLabel, checkedLabel, lookupLabel, reportLabel, refresh])
        content.axis = .vertical
        content.spacing = 8
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = .init(top: 16, leading: 16, bottom: 16, trailing: 16)

        panel.backgroundColor = .secondarySystemBackground
        panel.layer.cornerRadius = 16
        panel.layer.borderWidth = 1
        panel.layer.borderColor = UIColor.separator.cgColor
        panel.isHidden = true
        panel.accessibilityIdentifier = "flsIPFloatingPanel"

        view.addSubview(toggle)
        view.addSubview(panel)
        panel.addSubview(content)
        [toggle, panel, content].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }

        let safe = view.safeAreaLayoutGuide
        let width = panel.widthAnchor.constraint(equalToConstant: 328)
        width.priority = .defaultHigh
        let height = panel.frameLayoutGuide.heightAnchor.constraint(equalTo: content.heightAnchor)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            toggle.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -14),
            toggle.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -54),
            toggle.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            toggle.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),
            panel.trailingAnchor.constraint(equalTo: toggle.trailingAnchor),
            panel.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 14),
            panel.bottomAnchor.constraint(equalTo: toggle.topAnchor, constant: -10),
            panel.topAnchor.constraint(greaterThanOrEqualTo: safe.topAnchor, constant: 12),
            width,
            height,
            content.leadingAnchor.constraint(equalTo: panel.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: panel.contentLayoutGuide.trailingAnchor),
            content.topAnchor.constraint(equalTo: panel.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: panel.contentLayoutGuide.bottomAnchor),
            content.widthAnchor.constraint(equalTo: panel.frameLayoutGuide.widthAnchor)
        ])

        gate.monitor.$address.sink { [weak self] address in
            self?.addressLabel.text = address?.description ?? "尚未获取"
        }.store(in: &observations)
        gate.monitor.$lastCheckedAt.sink { [weak self] date in
            self?.checkedLabel.text = date.map { "最近成功：\($0.formatted(date: .omitted, time: .standard))" }
            self?.checkedLabel.isHidden = date == nil
        }.store(in: &observations)
        gate.monitor.$status.combineLatest(gate.$reportStatus).sink { [weak self] status, reportStatus in
            self?.show(status, reportStatus: reportStatus)
        }.store(in: &observations)
    }

    func containsControl(at point: CGPoint) -> Bool {
        [toggle, panel].contains { control in
            !control.isHidden && control.bounds.contains(view.convert(point, to: control))
        }
    }

    private func togglePanel() {
        panel.isHidden.toggle()
        toggle.accessibilityValue = panel.isHidden ? "已收起" : "已展开"
        UIAccessibility.post(notification: .layoutChanged, argument: panel.isHidden ? toggle : addressLabel)
    }

    private func show(_ status: PublicIPMonitor.Status, reportStatus: IPStartupGate.ReportStatus) {
        let canRefresh: Bool
        switch status {
        case .current, .failed: canRefresh = true
        default: canRefresh = false
        }
        switch status {
        case .stopped: lookupLabel.text = "监听已暂停"
        case .waitingForNetwork: lookupLabel.text = "正在检查网络"
        case .offline: lookupLabel.text = "网络不可用"
        case .checking: lookupLabel.text = "正在获取 IPv4"
        case .current: lookupLabel.text = "正在自动监听"
        case .failed: lookupLabel.text = "查询失败，可手动重试"
        }
        switch reportStatus {
        case .unconfigured: reportLabel.text = "未配置上报回调"
        case .ready: reportLabel.text = "等待上报"
        case .sending: reportLabel.text = "正在上报"
        case .sent: reportLabel.text = "上报成功"
        case .failed: reportLabel.text = "上报失败，下次查询后重试"
        }
        refresh.isEnabled = canRefresh && reportStatus != .sending
    }
}
#endif

#if os(iOS)
import Combine
import UIKit

final class StartupWaitingViewController: UIViewController {
    private let gate: IPStartupGate
    private let progress = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private var observation: AnyCancellable?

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
        view.backgroundColor = .systemBackground
        view.accessibilityIdentifier = "ipStartupWaiting"
        view.accessibilityViewIsModal = true

        let title = UILabel()
        title.text = "获取公网 IPv4"
        title.font = .preferredFont(forTextStyle: .title2)
        title.adjustsFontForContentSizeCategory = true
        title.accessibilityTraits.insert(.header)

        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.adjustsFontForContentSizeCategory = true
        progress.hidesWhenStopped = true
        retryButton.setTitle("重试", for: .normal)
        retryButton.addAction(UIAction { [weak self] _ in self?.gate.retry() }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, progress, statusLabel, retryButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24)
        ])

        observation = gate.monitor.$status.sink { [weak self] status in
            self?.show(status)
        }
    }

    private func show(_ status: PublicIPMonitor.Status) {
        retryButton.isHidden = true
        progress.stopAnimating()

        switch status {
        case .offline:
            statusLabel.text = "网络不可用，联网后自动重试"
        case .failed(let message):
            statusLabel.text = "查询失败\n\(message)"
            retryButton.isHidden = false
        case .stopped, .waitingForNetwork, .checking, .current:
            statusLabel.text = "正在查询"
            progress.startAnimating()
        }
    }
}
#endif

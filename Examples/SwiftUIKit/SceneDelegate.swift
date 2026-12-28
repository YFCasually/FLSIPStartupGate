import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: scene)
        window.rootViewController = DashboardViewController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

private final class DashboardViewController: UIViewController {
    private var count = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let heading = UILabel()
        heading.text = "Swift UIKit 业务首页"
        heading.font = .preferredFont(forTextStyle: .title2)
        heading.accessibilityTraits.insert(.header)

        let button = UIButton(type: .system)
        button.setTitle("点击次数 0", for: .normal)
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self else { return }
            count += 1
            button?.setTitle("点击次数 \(count)", for: .normal)
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [heading, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
        ])
    }
}

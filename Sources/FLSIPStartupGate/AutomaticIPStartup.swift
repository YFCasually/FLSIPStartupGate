#if os(iOS)
import Combine
import UIKit

// Called by the Objective-C hooks. UIKit window callbacks stay on the main thread.
@_cdecl("FLSIPStartupGateDidFinishLaunching")
@_spi(StartupHooks)
public func flsIPStartupGateDidFinishLaunching() {
    MainActor.assumeIsolated {
        AutomaticIPStartup.shared.didFinishLaunching()
    }
}

@_cdecl("FLSIPStartupGateWindowNeedsCover")
@_spi(StartupHooks)
public func flsIPStartupGateWindowNeedsCover(_ pointer: UnsafeRawPointer) {
    guard Thread.isMainThread else { return }
    let window = Unmanaged<UIWindow>.fromOpaque(pointer).takeUnretainedValue()
    MainActor.assumeIsolated {
        AutomaticIPStartup.shared.cover(window)
    }
}

@MainActor
private final class AutomaticIPStartup: NSObject {
    static let shared = AutomaticIPStartup()

    private let gate = IPStartupGate.shared
    private var ready: AnyCancellable?
    // nil identifies a legacy window outside the scene lifecycle.
    private var covers: [ObjectIdentifier?: StartupWaitingWindow] = [:]
    private var floatingWindows: [ObjectIdentifier?: IPFloatingWindow] = [:]
    private var isOpen = false

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(coverVisibleWindows),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didEnterBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneWillEnterForeground(_:)),
                           name: UIScene.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneDidDisconnect(_:)),
                           name: UIScene.didDisconnectNotification, object: nil)
        center.addObserver(self, selector: #selector(windowDidAppear(_:)),
                           name: UIWindow.didBecomeVisibleNotification, object: nil)
        center.addObserver(self, selector: #selector(windowDidAppear(_:)),
                           name: UIWindow.didBecomeKeyNotification, object: nil)

        ready = gate.$startupState.first { $0 == .open }.sink { [weak self] _ in
            self?.open()
        }
    }

    func didFinishLaunching() {
        guard UIApplication.shared.applicationState != .background else { return }
        willEnterForeground()
    }

    @objc private func willEnterForeground() {
        gate.start()
        coverVisibleWindows()
    }

    @objc private func didEnterBackground() {
        gate.stop()
    }

    @objc private func sceneWillEnterForeground(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene else { return }
        for window in scene.windows {
            cover(window, enteringForeground: true)
        }
    }

    @objc private func sceneDidDisconnect(_ notification: Notification) {
        guard let scene = notification.object as? UIWindowScene else { return }
        let key = ObjectIdentifier(scene)
        covers.removeValue(forKey: key)?.dismiss(restoreKey: false)
        floatingWindows.removeValue(forKey: key)?.isHidden = true
    }

    @objc private func windowDidAppear(_ notification: Notification) {
        guard let window = notification.object as? UIWindow,
              !(window is StartupWaitingWindow), !(window is IPFloatingWindow) else { return }
        // Let UIKit finish changing visibility and key-window state in this callback.
        Task { @MainActor [weak self, weak window] in
            if let window { self?.cover(window) }
        }
    }

    @objc private func coverVisibleWindows() {
        let application = UIApplication.shared
        for case let scene as UIWindowScene in application.connectedScenes {
            for window in scene.windows {
                cover(window)
            }
        }
        if let window = application.delegate?.window ?? nil {
            cover(window)
        }
    }

    func cover(_ window: UIWindow, enteringForeground: Bool = false) {
        guard !(window is StartupWaitingWindow), !(window is IPFloatingWindow), !window.isHidden else { return }
        let scene = window.windowScene
        if let scene {
            guard scene.session.role == .windowApplication,
                  enteringForeground || scene.activationState != .background else { return }
        } else {
            guard UIApplication.shared.connectedScenes.isEmpty,
                  Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") == nil else { return }
        }

        let key = scene.map(ObjectIdentifier.init)
        if !isOpen {
            let cover: StartupWaitingWindow
            if let existing = covers[key] {
                cover = existing
            } else {
                cover = scene.map(StartupWaitingWindow.init(windowScene:)) ?? StartupWaitingWindow(frame: window.screen.bounds)
                cover.rootViewController = StartupWaitingViewController(gate: gate)
                covers[key] = cover
            }
            cover.show(over: window)
        }

        let highest = max(window.windowLevel.rawValue, covers[key]?.windowLevel.rawValue ?? UIWindow.Level.alert.rawValue)
        if let floating = floatingWindows[key] {
            if floating.windowLevel.rawValue <= highest {
                floating.windowLevel = UIWindow.Level(rawValue: highest + 1)
            }
            return
        }

        let floating = scene.map(IPFloatingWindow.init(windowScene:)) ?? IPFloatingWindow(frame: window.screen.bounds)
        floating.backgroundColor = .clear
        floating.rootViewController = IPFloatingViewController(gate: gate)
        floating.windowLevel = UIWindow.Level(rawValue: highest + 1)
        floatingWindows[key] = floating
        floating.isHidden = false
    }

    private func open() {
        // Mark the windows as open before dismissing the covers triggers UIKit callbacks.
        isOpen = true
        for cover in covers.values {
            cover.dismiss(restoreKey: true)
        }
        covers.removeAll()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

@MainActor
private final class StartupWaitingWindow: UIWindow {
    private struct HostWindow {
        weak var window: UIWindow?
        let interactionEnabled: Bool
        let accessibilityHidden: Bool
    }

    private var hosts: [ObjectIdentifier: HostWindow] = [:]
    private weak var preferredHost: UIWindow?
    private var isMakingKey = false

    func show(over window: UIWindow) {
        if window.isKeyWindow || preferredHost == nil || preferredHost?.isHidden == true {
            preferredHost = window
        }
        let id = ObjectIdentifier(window)
        if hosts[id]?.window == nil {
            hosts[id] = HostWindow(window: window,
                                   interactionEnabled: window.isUserInteractionEnabled,
                                   accessibilityHidden: window.accessibilityElementsHidden)
        }
        window.isUserInteractionEnabled = false
        window.accessibilityElementsHidden = true

        let highest = hosts.values.compactMap { host -> CGFloat? in
            guard let window = host.window, !window.isHidden else { return nil }
            return window.windowLevel.rawValue
        }.max() ?? window.windowLevel.rawValue
        windowLevel = UIWindow.Level(rawValue: max(highest, UIWindow.Level.alert.rawValue) + 1)

        guard !isMakingKey, isHidden || !isKeyWindow else { return }
        let wasHidden = isHidden
        isMakingKey = true
        makeKeyAndVisible()
        isMakingKey = false
        if wasHidden {
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }

    func dismiss(restoreKey: Bool) {
        let shouldRestoreKey = restoreKey && isKeyWindow
        let host = preferredHost.flatMap { $0.isHidden ? nil : $0 }
            ?? hosts.values.compactMap(\.window).first { !$0.isHidden }
        for state in hosts.values {
            state.window?.isUserInteractionEnabled = state.interactionEnabled
            state.window?.accessibilityElementsHidden = state.accessibilityHidden
        }
        hosts.removeAll()
        isHidden = true
        if shouldRestoreKey { host?.makeKey() }
    }
}
#endif

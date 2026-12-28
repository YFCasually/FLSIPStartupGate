import Combine
import Foundation

/// Coordinates the first IPv4 observation and optional reporting across windows.
@MainActor
public final class IPStartupGate: ObservableObject {
    public typealias Reporter = @Sendable (PublicIPAddress) async throws -> Void

    /// The process-wide gate used by the automatic startup hook on iOS.
    public static let shared = IPStartupGate()

    public let monitor: PublicIPMonitor

    /// The first IPv4 observed in this process. A non-nil value opens the business UI.
    @Published public private(set) var initialAddress: PublicIPAddress?

    private var report: Reporter?
    private var reportTask: Task<Void, Never>?
    private var reportingAddress: PublicIPAddress?
    private var pendingReport: PublicIPAddress?
    private var acknowledgedAddress: PublicIPAddress?

    /// The optional reporter receives the first address and subsequent changes.
    /// Return on acknowledged success and throw to retry on a later successful lookup.
    public convenience init(pollInterval: TimeInterval = 30, report: Reporter? = nil) {
        self.init(monitor: PublicIPMonitor(pollInterval: pollInterval), report: report)
    }

    init(monitor: PublicIPMonitor, report: Reporter? = nil) {
        self.monitor = monitor
        self.report = report
        monitor.onObservation = { [weak self] address in
            self?.observe(address)
        }
    }

    deinit {
        reportTask?.cancel()
    }

    public func start() {
        monitor.start()
    }

    public func stop() {
        pendingReport = nil
        monitor.stop()
    }

    /// Retries a failed startup lookup. Calls while a lookup is in flight are coalesced.
    public func retry() {
        guard initialAddress == nil, case .failed = monitor.status else { return }
        monitor.refresh()
    }

    /// Installs the optional reporter once. If monitoring already has an address,
    /// delivers the latest address immediately.
    public func registerReporter(_ report: @escaping Reporter) {
        guard self.report == nil else { return }
        self.report = report
        if let address = monitor.address {
            enqueueReport(address, using: report)
        }
    }

    private func observe(_ address: PublicIPAddress) {
        if initialAddress == nil {
            initialAddress = address
        }

        guard let report else { return }
        enqueueReport(address, using: report)
    }

    private func enqueueReport(_ address: PublicIPAddress, using report: @escaping Reporter) {
        if let reportingAddress {
            pendingReport = address == reportingAddress ? nil : address
        } else if address != acknowledgedAddress {
            send(address, using: report)
        }
    }

    private func send(_ address: PublicIPAddress, using report: @escaping Reporter) {
        reportingAddress = address
        reportTask = Task { [weak self] in
            let acknowledged: PublicIPAddress?
            do {
                try Task.checkCancellation()
                try await report(address)
                acknowledged = address
            } catch {
                acknowledged = nil
            }
            self?.finishReport(acknowledged: acknowledged, using: report)
        }
    }

    private func finishReport(acknowledged: PublicIPAddress?, using report: @escaping Reporter) {
        acknowledgedAddress = acknowledged
        reportingAddress = nil
        reportTask = nil

        let next = pendingReport
        pendingReport = nil
        if let next, next != acknowledged {
            send(next, using: report)
        }
    }
}

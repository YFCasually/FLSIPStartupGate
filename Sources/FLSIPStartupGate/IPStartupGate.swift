import Combine
import Foundation

/// Coordinates the first IPv4 observation and optional reporting across windows.
@MainActor
public final class IPStartupGate: ObservableObject {
    public typealias Reporter = @Sendable (PublicIPAddress) async throws -> Void

    enum ReportStatus: Equatable {
        case unconfigured, ready, sending, sent, failed
    }

    enum StartupState: Equatable {
        case waiting, delaying, open
    }

    /// The process-wide gate used by the automatic startup hook on iOS.
    public static let shared = IPStartupGate()

    public let monitor: PublicIPMonitor

    /// The first IPv4 observed in this process.
    @Published public private(set) var initialAddress: PublicIPAddress?
    @Published private(set) var reportStatus: ReportStatus
    @Published private(set) var startupState: StartupState = .waiting

    private var report: Reporter?
    private var reportTask: Task<Void, Never>?
    private var openingTask: Task<Void, Never>?
    private var reportingAddress: PublicIPAddress?
    private var pendingReport: (address: PublicIPAddress, force: Bool)?
    private var acknowledgedAddress: PublicIPAddress?
    private var reportAfterRefresh = false

    /// The optional reporter receives the first address and subsequent changes.
    /// Return on acknowledged success and throw to retry on a later successful lookup.
    public convenience init(pollInterval: TimeInterval = 30, report: Reporter? = nil) {
        self.init(monitor: PublicIPMonitor(pollInterval: pollInterval), report: report)
    }

    init(monitor: PublicIPMonitor, report: Reporter? = nil) {
        self.monitor = monitor
        self.report = report
        reportStatus = report == nil ? .unconfigured : .ready
        monitor.onObservation = { [weak self] address in
            self?.observe(address)
        }
    }

    deinit {
        reportTask?.cancel()
        openingTask?.cancel()
    }

    public func start() {
        monitor.start()
    }

    public func stop() {
        pendingReport = nil
        reportAfterRefresh = false
        monitor.stop()
    }

    /// Retries a failed startup lookup or report. In-flight lookups are coalesced.
    public func retry() {
        guard startupState == .waiting else { return }
        switch monitor.status {
        case .failed:
            monitor.refresh()
        case .current where reportStatus == .failed:
            monitor.refresh()
        default:
            break
        }
    }

    /// Fetches a fresh IPv4 before reporting it, even if that address was already acknowledged.
    /// A failed lookup leaves the report pending until a later successful observation.
    public func refreshAndReport() {
        guard monitor.canRefresh else { return }
        reportAfterRefresh = true
        monitor.refresh()
    }

    /// Installs the optional reporter once. If monitoring already has an address,
    /// delivers the latest address immediately.
    public func registerReporter(_ report: @escaping Reporter) {
        guard self.report == nil else { return }
        self.report = report
        if startupState == .delaying {
            openingTask?.cancel()
            openingTask = nil
            startupState = .waiting
        }
        reportStatus = .ready
        if let address = monitor.address {
            enqueueReport(address, using: report)
        }
    }

    private func observe(_ address: PublicIPAddress) {
        let force = reportAfterRefresh
        reportAfterRefresh = false
        if initialAddress == nil {
            initialAddress = address
        }

        guard let report else {
            scheduleOpening()
            return
        }
        enqueueReport(address, force: force, using: report)
    }

    private func scheduleOpening() {
        guard startupState == .waiting else { return }
        openingTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
                try Task.checkCancellation()
            } catch {
                return
            }
            self?.openingTask = nil
            self?.startupState = .open
        }
        startupState = .delaying
    }

    private func enqueueReport(_ address: PublicIPAddress, force: Bool = false, using report: @escaping Reporter) {
        if let reportingAddress {
            let pendingForce = force || (pendingReport?.address == address && pendingReport?.force == true)
            pendingReport = address != reportingAddress || pendingForce ? (address, pendingForce) : nil
        } else if force || address != acknowledgedAddress {
            send(address, using: report)
        }
    }

    private func send(_ address: PublicIPAddress, using report: @escaping Reporter) {
        reportingAddress = address
        reportStatus = .sending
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
        if acknowledged != nil {
            scheduleOpening()
        }

        let next = pendingReport
        pendingReport = nil
        if let next, next.force || next.address != acknowledged {
            send(next.address, using: report)
        } else {
            reportStatus = acknowledged == nil ? .failed : .sent
        }
    }
}

import Foundation
import Network
import Observation

/// A change between two successful public IP observations.
public struct IPChange: Equatable, Sendable {
    public let previous: PublicIPAddress
    public let current: PublicIPAddress
    public let observedAt: Date
}

/// Rechecks the public IP when the system reports a path update and at a fixed interval.
@MainActor
@Observable
public final class PublicIPMonitor {
    public enum Status: Equatable, Sendable {
        case stopped
        case waitingForNetwork
        case offline
        case checking
        case current
        case failed(String)
    }

    public private(set) var status: Status = .stopped
    public private(set) var address: PublicIPAddress?
    public private(set) var lastCheckedAt: Date?
    public private(set) var lastChange: IPChange?

    public var canRefresh: Bool {
        switch status {
        case .checking, .current, .failed: true
        case .stopped, .waitingForNetwork, .offline: false
        }
    }

    private let pollInterval: Duration
    private let pathDebounce: Duration
    private let pathUpdates: () -> AsyncStream<NWPath.Status>
    private let lookup: @Sendable () async throws -> PublicIPAddress
    @ObservationIgnored private var pathTask: Task<Void, Never>?
    @ObservationIgnored private var probeTask: Task<Void, Never>?

    /// Creates a monitor with a positive delay between successive lookups.
    public convenience init(pollInterval: Duration = .seconds(30)) {
        self.init(
            pollInterval: pollInterval,
            pathDebounce: .milliseconds(350),
            pathUpdates: Self.networkPathUpdates,
            lookup: IPifyClient.fetchAddress
        )
    }

    init(
        pollInterval: Duration,
        pathDebounce: Duration,
        pathUpdates: @escaping () -> AsyncStream<NWPath.Status>,
        lookup: @escaping @Sendable () async throws -> PublicIPAddress
    ) {
        precondition(pollInterval > .zero, "The polling interval must be positive.")
        self.pollInterval = pollInterval
        self.pathDebounce = pathDebounce
        self.pathUpdates = pathUpdates
        self.lookup = lookup
    }

    deinit {
        pathTask?.cancel()
        probeTask?.cancel()
    }

    /// Starts monitoring. Call this when the app becomes active.
    public func start() {
        guard pathTask == nil else { return }
        status = .waitingForNetwork
        let updates = pathUpdates()
        pathTask = Task { [weak self] in
            for await path in updates {
                if !Task.isCancelled {
                    self?.handlePathUpdate(path)
                }
            }
        }
    }

    /// Cancels monitoring and in-flight requests while retaining the last successful observation.
    public func stop() {
        pathTask?.cancel()
        pathTask = nil
        probeTask?.cancel()
        probeTask = nil
        status = .stopped
    }

    /// Immediately rechecks the public IP when the network path permits a connection.
    public func refresh() {
        guard canRefresh else { return }
        scheduleProbe(after: .zero)
    }

    private static func networkPathUpdates() -> AsyncStream<NWPath.Status> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                // Distinct paths can have the same status, such as Wi-Fi and cellular.
                continuation.yield(path.status)
            }
            continuation.onTermination = { _ in
                monitor.pathUpdateHandler = nil
                monitor.cancel()
            }
            monitor.start(queue: DispatchQueue(label: "IPMonitoring.NetworkPath"))
        }
    }

    private func handlePathUpdate(_ path: NWPath.Status) {
        switch path {
        case .satisfied, .requiresConnection:
            scheduleProbe(after: pathDebounce)
        case .unsatisfied:
            suspendProbing()
        @unknown default:
            suspendProbing()
        }
    }

    private func suspendProbing() {
        probeTask?.cancel()
        probeTask = nil
        status = .offline
    }

    private func scheduleProbe(after delay: Duration) {
        probeTask?.cancel()
        status = .checking
        probeTask = Task { [weak self, lookup, pollInterval] in
            do {
                try await Task.sleep(for: delay)
                while !Task.isCancelled, self != nil {
                    self?.status = .checking
                    do {
                        let result = try await lookup()
                        try Task.checkCancellation()
                        self?.record(result, at: .now)
                    } catch {
                        guard !Task.isCancelled else { return }
                        self?.status = .failed(error.localizedDescription)
                    }
                    try await Task.sleep(for: pollInterval)
                }
            } catch {
                // Cancelling this task also interrupts its debounce or polling delay.
            }
        }
    }

    private func record(_ result: PublicIPAddress, at date: Date) {
        if let address, address != result {
            lastChange = IPChange(previous: address, current: result, observedAt: date)
        }
        address = result
        lastCheckedAt = date
        status = .current
    }
}

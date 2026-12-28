import Combine
import Foundation
import Network

/// A change between two successful public IPv4 observations.
public struct IPChange: Equatable, Sendable {
    public let previous: PublicIPAddress
    public let current: PublicIPAddress
    public let observedAt: Date
}

/// Rechecks the public IPv4 address on path updates and at a fixed interval.
@MainActor
public final class PublicIPMonitor: ObservableObject {
    public enum Status: Equatable, Sendable {
        case stopped
        case waitingForNetwork
        case offline
        case checking
        case current
        case failed(String)
    }

    @Published public private(set) var status: Status = .stopped
    @Published public private(set) var address: PublicIPAddress?
    @Published public private(set) var lastCheckedAt: Date?
    @Published public private(set) var lastChange: IPChange?

    public var canRefresh: Bool {
        switch status {
        case .current, .failed: true
        case .stopped, .waitingForNetwork, .offline, .checking: false
        }
    }

    var onObservation: ((PublicIPAddress) -> Void)?

    private let pollInterval: UInt64
    private let pathDebounce: UInt64
    private let pathUpdates: () -> AsyncStream<NWPath.Status>
    private let lookup: @Sendable () async throws -> PublicIPAddress
    private var pathTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?

    /// Creates a monitor with a positive delay in seconds between successive lookups.
    public convenience init(pollInterval: TimeInterval = 30) {
        self.init(
            pollInterval: pollInterval,
            pathDebounce: 0.35,
            pathUpdates: Self.networkPathUpdates,
            lookup: IPifyClient.fetchAddress
        )
    }

    @available(iOS 16, macOS 13, *)
    public convenience init(pollInterval: Duration) {
        let (seconds, attoseconds) = pollInterval.components
        self.init(pollInterval: Double(seconds) + Double(attoseconds) / 1e18)
    }

    init(
        pollInterval: TimeInterval,
        pathDebounce: TimeInterval,
        pathUpdates: @escaping () -> AsyncStream<NWPath.Status>,
        lookup: @escaping @Sendable () async throws -> PublicIPAddress
    ) {
        precondition(pollInterval.isFinite && pollInterval > 0, "The polling interval must be positive and finite.")
        self.pollInterval = Self.nanoseconds(pollInterval)
        self.pathDebounce = Self.nanoseconds(pathDebounce)
        self.pathUpdates = pathUpdates
        self.lookup = lookup
    }

    private static func nanoseconds(_ seconds: TimeInterval) -> UInt64 {
        UInt64(exactly: (seconds * 1e9).rounded(.up)) ?? .max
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

    /// Rechecks the public IPv4 address if a usable path is available and no check is in progress.
    public func refresh() {
        guard canRefresh else { return }
        scheduleProbe(after: 0)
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
            monitor.start(queue: DispatchQueue(label: "FLSIPStartupGate.NetworkPath"))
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

    private func scheduleProbe(after delay: UInt64) {
        probeTask?.cancel()
        status = .checking
        probeTask = Task { [weak self, lookup, pollInterval] in
            do {
                try await Task.sleep(nanoseconds: delay)
                while !Task.isCancelled, self != nil {
                    self?.status = .checking
                    do {
                        let result = try await lookup()
                        try Task.checkCancellation()
                        guard result.isPublicIPv4 else { throw IPifyClient.LookupError.invalidAddress }
                        self?.record(result, at: .now)
                    } catch {
                        guard !Task.isCancelled else { return }
                        self?.status = .failed(error.localizedDescription)
                    }
                    try await Task.sleep(nanoseconds: pollInterval)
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
        onObservation?(result)
    }
}

import Combine
import Foundation
import Network
import Testing
@testable import FLSIPStartupGate

@MainActor
struct IPStartupGateTests {
    @Test func staysClosedUntilIPv4AndRetainsTheFirstAddressWhenMonitoringRestarts() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let foregroundPaths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        var updates = [paths.stream, foregroundPaths.stream]
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { updates.removeFirst() }, lookup: { try await lookup.fetch() }
        )
        let gate = IPStartupGate(monitor: monitor)
        defer { gate.stop() }
        let clock = ContinuousClock()
        var openings: [ContinuousClock.Instant] = []
        let observation = gate.$startupState.filter { $0 == .open }.sink { _ in openings.append(clock.now) }
        defer { observation.cancel() }

        gate.start()
        gate.start()
        paths.continuation.yield(.unsatisfied)
        try await waitUntil { monitor.status == .offline }
        gate.retry()
        #expect(await lookup.count == 0)
        #expect(openings.isEmpty)

        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 1 }
        #expect(gate.initialAddress == nil)
        #expect(!monitor.canRefresh)
        monitor.refresh()
        gate.retry()
        let ipv6 = try #require(PublicIPAddress("2001:db8::1"))
        await lookup.complete(0, with: ipv6)
        try await waitUntil {
            if case .failed = monitor.status { return true }
            return false
        }
        #expect(openings.isEmpty)

        gate.retry()
        gate.retry()
        try await waitUntil { await lookup.count >= 2 }
        #expect(await lookup.count == 2)
        let first = try #require(PublicIPAddress("1.1.1.1"))
        let lookupCompletedAt = clock.now
        await lookup.complete(1, with: first)
        try await waitUntil { gate.startupState == .delaying }
        #expect(gate.initialAddress == first)
        #expect(openings.isEmpty)
        try await waitUntil(timeout: .seconds(5)) { gate.startupState == .open }
        let openedAt = try #require(openings.first)
        #expect(lookupCompletedAt.duration(to: openedAt) >= .seconds(3))

        gate.stop()
        #expect(monitor.status == .stopped)
        #expect(gate.initialAddress == first)
        gate.start()
        foregroundPaths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 3 }
        let updated = try #require(PublicIPAddress("8.8.8.8"))
        await lookup.complete(2, with: updated)
        try await waitUntil { monitor.address == updated }
        #expect(monitor.lastChange?.current == updated)
        #expect(openings == [openedAt])
    }

    @Test func reportFailureKeepsGateOpenAndRetriesTheAddressAfterAnotherLookup() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let reports = PendingReports()
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        let gate = IPStartupGate(monitor: monitor, report: { try await reports.send($0) })
        defer { gate.stop() }
        let first = try #require(PublicIPAddress("1.1.1.1"))
        let updated = try #require(PublicIPAddress("8.8.8.8"))

        gate.start()
        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 1 }
        await lookup.complete(0, with: first)
        try await waitUntil { await reports.addresses == [first] }
        #expect(gate.initialAddress == first)
        await reports.finish(0)
        try await waitUntil(timeout: .seconds(5)) { gate.startupState == .open }

        monitor.refresh()
        try await waitUntil { await lookup.count == 2 }
        await lookup.complete(1, with: updated)
        try await waitUntil { await reports.addresses == [first, updated] }
        await reports.finish(1, error: URLError(.cannotConnectToHost))
        try await waitUntil { gate.reportStatus == .failed }
        #expect(gate.startupState == .open)
        #expect(gate.initialAddress == first)

        monitor.refresh()
        try await waitUntil { await lookup.count == 3 }
        await lookup.complete(2, with: updated)
        try await waitUntil { await reports.addresses == [first, updated, updated] }
        await reports.finish(2)

        monitor.refresh()
        try await waitUntil { await lookup.count == 4 }
        await lookup.complete(3, with: updated)
        try await waitUntil { monitor.status == .current }
        #expect(await reports.addresses == [first, updated, updated])
    }

    @Test func registeringDuringDelayWaitsForASuccessfulReportAndRestartsTheDelay() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let reports = PendingReports()
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        let gate = IPStartupGate(monitor: monitor)
        defer { gate.stop() }

        let first = try #require(PublicIPAddress("1.1.1.1"))
        let latest = try #require(PublicIPAddress("8.8.8.8"))
        gate.start()
        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 1 }
        await lookup.complete(0, with: first)
        try await waitUntil { gate.startupState == .delaying }
        monitor.refresh()
        try await waitUntil { await lookup.count == 2 }
        await lookup.complete(1, with: latest)
        try await waitUntil { monitor.address == latest }

        gate.registerReporter { try await reports.send($0) }
        try await waitUntil { await reports.addresses == [latest] }
        #expect(gate.startupState == .waiting)
        await reports.finish(0, error: URLError(.cannotConnectToHost))
        try await waitUntil { gate.reportStatus == .failed }
        #expect(gate.startupState == .waiting)

        gate.retry()
        try await waitUntil { await lookup.count == 3 }
        await lookup.complete(2, with: latest)
        try await waitUntil { await reports.addresses == [latest, latest] }
        let clock = ContinuousClock()
        let reportedAt = clock.now
        await reports.finish(1)
        try await waitUntil { gate.startupState == .delaying }
        try await waitUntil(timeout: .seconds(5)) { gate.startupState == .open }
        #expect(reportedAt.duration(to: clock.now) >= .seconds(3))
    }

    @Test func manualRefreshReportsTheSameAddressAgainAfterAFreshLookup() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let reports = PendingReports()
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        let gate = IPStartupGate(monitor: monitor, report: { try await reports.send($0) })
        defer { gate.stop() }
        let address = try #require(PublicIPAddress("1.1.1.1"))

        gate.start()
        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 1 }
        await lookup.complete(0, with: address)
        try await waitUntil { await reports.addresses == [address] }
        await reports.finish(0)
        try await waitUntil { gate.reportStatus == .sent }

        gate.refreshAndReport()
        gate.refreshAndReport()
        try await waitUntil { await lookup.count == 2 }
        #expect(await reports.addresses == [address])
        await lookup.complete(1, with: address)
        try await waitUntil { await reports.addresses == [address, address] }
        await reports.finish(1, error: URLError(.cannotConnectToHost))
        try await waitUntil { gate.reportStatus == .failed }

        monitor.refresh()
        try await waitUntil { await lookup.count == 3 }
        await lookup.complete(2, with: address)
        try await waitUntil { await reports.addresses == [address, address, address] }
        await reports.finish(2)
        try await waitUntil { gate.reportStatus == .sent }
    }

    @Test func reportsOnlyTheNewestAddressObservedDuringAnInFlightReport() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let reports = PendingReports()
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        let gate = IPStartupGate(monitor: monitor, report: { try await reports.send($0) })
        defer { gate.stop() }
        let first = try #require(PublicIPAddress("1.1.1.1"))
        let intermediate = try #require(PublicIPAddress("8.8.8.8"))
        let latest = try #require(PublicIPAddress("9.9.9.9"))

        gate.start()
        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count == 1 }
        await lookup.complete(0, with: first)
        try await waitUntil { await reports.addresses == [first] }

        monitor.refresh()
        try await waitUntil { await lookup.count == 2 }
        await lookup.complete(1, with: intermediate)
        try await waitUntil { monitor.address == intermediate }

        monitor.refresh()
        try await waitUntil { await lookup.count == 3 }
        await lookup.complete(2, with: latest)
        try await waitUntil { monitor.address == latest }
        #expect(await reports.addresses == [first])
        await reports.finish(0, error: URLError(.cannotConnectToHost))
        try await waitUntil { await reports.addresses == [first, latest] }
        await reports.finish(1)
        #expect(gate.initialAddress == first)
    }
}

private actor PendingReports {
    private(set) var addresses: [PublicIPAddress] = []
    private var completions: [CheckedContinuation<Void, any Error>] = []

    func send(_ address: PublicIPAddress) async throws {
        addresses.append(address)
        try await withCheckedThrowingContinuation { completions.append($0) }
    }

    func finish(_ index: Int, error: (any Error)? = nil) {
        if let error {
            completions[index].resume(throwing: error)
        } else {
            completions[index].resume()
        }
    }
}

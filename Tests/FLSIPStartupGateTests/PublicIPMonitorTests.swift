import Foundation
import Network
import Testing
@testable import FLSIPStartupGate

@MainActor
struct PublicIPMonitorTests {
    @Test func pollingFindsChangesWithoutPathEvents() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let monitor = PublicIPMonitor(
            pollInterval: 0.03, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        defer { monitor.stop() }
        defer { paths.continuation.finish() }

        let initial = try #require(PublicIPAddress("1.1.1.1"))
        let updated = try #require(PublicIPAddress("8.8.8.8"))
        monitor.start()
        paths.continuation.yield(.satisfied)

        try await waitUntil { await lookup.count >= 1 }
        await lookup.complete(0, with: initial)
        try await waitUntil { await lookup.count >= 2 }
        #expect(monitor.address == initial)
        #expect(monitor.lastChange == nil)

        await lookup.complete(1, with: updated)
        try await waitUntil { await lookup.count >= 3 }
        let change = try #require(monitor.lastChange)
        let lastCheckedAt = monitor.lastCheckedAt
        #expect(change.previous == initial)
        #expect(change.current == updated)

        await lookup.fail(2)
        try await waitUntil { await lookup.count >= 4 }
        #expect(monitor.address == updated)
        #expect(monitor.lastCheckedAt == lastCheckedAt)
        #expect(monitor.lastChange == change)

        await lookup.complete(3, with: updated)
        try await waitUntil { await lookup.count >= 5 }
        #expect(monitor.lastChange == change)

        monitor.stop()
        await lookup.complete(4, with: updated)
    }

    @Test func aNewSatisfiedPathSupersedesARequestAndOfflinePreservesAddress() async throws {
        let paths = AsyncStream.makeStream(of: NWPath.Status.self)
        let lookup = PendingLookups()
        let monitor = PublicIPMonitor(
            pollInterval: 60, pathDebounce: 0,
            pathUpdates: { paths.stream }, lookup: { try await lookup.fetch() }
        )
        defer { monitor.stop() }
        defer { paths.continuation.finish() }

        let stale = try #require(PublicIPAddress("1.1.1.1"))
        let current = try #require(PublicIPAddress("8.8.8.8"))
        monitor.start()
        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count >= 1 }

        paths.continuation.yield(.satisfied)
        try await waitUntil { await lookup.count >= 2 }
        await lookup.complete(1, with: current)
        try await waitUntil { monitor.status == .current }

        paths.continuation.yield(.unsatisfied)
        try await waitUntil { monitor.status == .offline }
        await lookup.complete(0, with: stale)
        try await Task.sleep(for: .milliseconds(30))
        #expect(monitor.status == .offline)
        #expect(monitor.address == current)
        #expect(monitor.lastChange == nil)
    }
}

actor PendingLookups {
    private var pending: [CheckedContinuation<PublicIPAddress, any Error>?] = []

    var count: Int { pending.count }

    func fetch() async throws -> PublicIPAddress {
        try await withCheckedThrowingContinuation { pending.append($0) }
    }

    func complete(_ index: Int, with address: PublicIPAddress) {
        pending[index]?.resume(returning: address)
        pending[index] = nil
    }

    func fail(_ index: Int) {
        pending[index]?.resume(throwing: URLError(.cannotConnectToHost))
        pending[index] = nil
    }
}

@MainActor
func waitUntil(timeout: Duration = .seconds(2), _ condition: () async -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while !(await condition()) {
        try #require(clock.now < deadline, "Timed out waiting for monitor state")
        try await Task.sleep(for: .milliseconds(5))
    }
}

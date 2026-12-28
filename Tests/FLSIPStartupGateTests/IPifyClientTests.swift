import Foundation
import Testing
@testable import FLSIPStartupGate

struct IPifyClientTests {
    @Test func successfulIPifyLookupSkipsFallback() async throws {
        var requests: [URL] = []
        let address = try await IPifyClient.fetchAddress { url in
            requests.append(url)
            return (Data(#"{"ip":"1.1.1.1"}"#.utf8), try okResponse(url))
        }
        #expect(address == PublicIPAddress("1.1.1.1"))
        #expect(requests.map(\.host) == ["api.ipify.org"])
    }

    @Test(arguments: [
        "2001:db8::1", "::ffff:1.1.1.1", "invalid", "10.0.0.2", "100.64.0.2",
        "127.0.0.1", "192.0.2.1", "192.168.0.2", "224.0.0.1"
    ])
    func rejectsResponsesWithoutPublicIPv4(_ ip: String) {
        let data = Data(#"{"ip":"\#(ip)"}"#.utf8)
        #expect(throws: (any Error).self) {
            try IPifyClient.decodeAddress(from: data)
        }
    }

    @Test func usesFallbackWhenIPifyConnectionFails() async throws {
        var requests: [URL] = []
        let address = try await IPifyClient.fetchAddress { url in
            requests.append(url)
            if url.host == "api.ipify.org" {
                throw URLError(.cannotConnectToHost)
            }
            return (Data("8.8.8.8\n".utf8), try okResponse(url))
        }
        #expect(address == PublicIPAddress("8.8.8.8"))
        #expect(requests.map(\.host) == ["api.ipify.org", "checkip.amazonaws.com"])
    }

    @Test func fallbackAlsoRejectsIPv6() async {
        await #expect(throws: (any Error).self) {
            try await IPifyClient.fetchAddress { url in
                if url.host == "api.ipify.org" {
                    throw URLError(.cannotConnectToHost)
                }
                return (Data("2001:db8::2\n".utf8), try okResponse(url))
            }
        }
    }

    @Test func nonIPv4FromIPifyTriggersFallback() async throws {
        let address = try await IPifyClient.fetchAddress { url in
            let body = url.host == "api.ipify.org" ? #"{"ip":"2001:db8::1"}"# : "8.8.8.8\n"
            return (Data(body.utf8), try okResponse(url))
        }
        #expect(address == PublicIPAddress("8.8.8.8"))
    }

    @Test func cancelledLookupSkipsFallback() async {
        var requests: [URL] = []
        await #expect(throws: URLError(.cancelled)) {
            try await IPifyClient.fetchAddress { url in
                requests.append(url)
                throw URLError(.cancelled)
            }
        }
        #expect(requests.map(\.host) == ["api.ipify.org"])
    }

    private func okResponse(_ url: URL) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
    }
}

import Foundation

enum IPifyClient {
    private static let endpoint = URL(string: "https://api64.ipify.org?format=json")!

    private struct Response: Decodable {
        let ip: String
    }

    static func fetchAddress() async throws -> PublicIPAddress {
        // Use a fresh session so each probe can observe the current route.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(from: endpoint)
        guard let response = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LookupError.httpStatus(response.statusCode)
        }
        guard let address = PublicIPAddress(try JSONDecoder().decode(Response.self, from: data).ip) else {
            throw LookupError.invalidAddress
        }
        return address
    }

    private enum LookupError: LocalizedError {
        case httpStatus(Int)
        case invalidAddress

        var errorDescription: String? {
            switch self {
            case .httpStatus(let code): "ipify returned HTTP \(code)."
            case .invalidAddress: "ipify returned an invalid IP address."
            }
        }
    }
}

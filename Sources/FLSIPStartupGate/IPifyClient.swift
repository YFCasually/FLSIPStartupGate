import Foundation

enum IPifyClient {
    private static let endpoint = URL(string: "https://api.ipify.org?format=json")!
    private static let fallbackEndpoint = URL(string: "https://checkip.amazonaws.com/")!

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

        return try await fetchAddress(load: { try await session.data(from: $0) })
    }

    static func fetchAddress(
        load: (URL) async throws -> (Data, URLResponse)
    ) async throws -> PublicIPAddress {
        do {
            let data = try await fetchData(from: endpoint, load: load)
            return try decodeAddress(from: data)
        } catch let ipifyError {
            try Task.checkCancellation()
            if ipifyError is CancellationError || (ipifyError as? URLError)?.code == .cancelled {
                throw ipifyError
            }

            do {
                let data = try await fetchData(from: fallbackEndpoint, load: load)
                let ip = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let address = try validateIPv4(ip)
                #if DEBUG
                print("FLSIPStartupGate: received a valid IPv4 from checkip.amazonaws.com.")
                #endif
                return address
            } catch let fallbackError {
                try Task.checkCancellation()
                throw LookupError.unavailable(ipify: ipifyError, fallback: fallbackError)
            }
        }
    }

    private static func fetchData(
        from endpoint: URL,
        load: (URL) async throws -> (Data, URLResponse)
    ) async throws -> Data {
        let (data, response) = try await load(endpoint)
        guard let response = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw LookupError.httpStatus(response.statusCode)
        }
        return data
    }

    static func decodeAddress(from data: Data) throws -> PublicIPAddress {
        let payload = try JSONDecoder().decode(Response.self, from: data)
        return try validateIPv4(payload.ip)
    }

    private static func validateIPv4(_ ip: String) throws -> PublicIPAddress {
        guard let address = PublicIPAddress(ip), address.isPublicIPv4 else {
            throw LookupError.invalidAddress
        }
        return address
    }

    enum LookupError: LocalizedError {
        case httpStatus(Int)
        case invalidAddress
        case unavailable(ipify: any Error, fallback: any Error)

        var errorDescription: String? {
            switch self {
            case .httpStatus(let code): "HTTP \(code)."
            case .invalidAddress: "The response did not contain a valid public IPv4 address."
            case .unavailable(let ipify, let fallback):
                "ipify: \(ipify.localizedDescription)\nAWS Check IP: \(fallback.localizedDescription)"
            }
        }
    }
}

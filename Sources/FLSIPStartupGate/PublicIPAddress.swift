import Network

/// The address observed by the public IP discovery service.
public enum PublicIPAddress: Equatable, Sendable, CustomStringConvertible {
    case ipv4(IPv4Address)
    case ipv6(IPv6Address)

    public init?(_ string: String) {
        if let address = IPv4Address(string) {
            self = .ipv4(address)
        } else if let address = IPv6Address(string) {
            self = .ipv6(address)
        } else {
            return nil
        }
    }

    public var description: String {
        switch self {
        case .ipv4(let address): address.debugDescription
        case .ipv6(let address): address.debugDescription
        }
    }

    var isPublicIPv4: Bool {
        guard case .ipv4(let address) = self else { return false }
        let octets = Array(address.rawValue)
        // Exclude non-global IPv4 special-use ranges and multicast.
        switch (octets[0], octets[1], octets[2], octets[3]) {
        case (192, 0, 0, 9...10):
            return true
        case (0, _, _, _), (10, _, _, _), (100, 64...127, _, _), (127, _, _, _),
             (169, 254, _, _), (172, 16...31, _, _), (192, 0, 0, _), (192, 0, 2, _),
             (192, 88, 99, _), (192, 168, _, _), (198, 18...19, _, _),
             (198, 51, 100, _), (203, 0, 113, _), (224...255, _, _, _):
            return false
        default:
            return true
        }
    }
}

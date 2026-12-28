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
}

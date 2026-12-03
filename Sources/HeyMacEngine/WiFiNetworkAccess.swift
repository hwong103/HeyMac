import CoreWLAN
import Foundation

public struct WiFiNetworkIdentity: Hashable, Sendable, Identifiable {
    public let ssidData: Data
    public let name: String
    public var id: Data { ssidData }

    public init(ssidData: Data, name: String) {
        self.ssidData = ssidData
        self.name = name
    }
}

/// Reads only the currently associated network name. CoreWLAN returns nil when
/// Location Services is disabled, Hey Mac lacks authorization, or Wi-Fi is absent.
public enum WiFiNetworkAccess {
    public static func currentNetwork() -> WiFiNetworkIdentity? {
        guard let bytes = CWWiFiClient.shared().interface()?.ssidData(), !bytes.isEmpty else { return nil }
        let name = String(data: bytes, encoding: .utf8)
            ?? String(data: bytes, encoding: .windowsCP1252)
            ?? bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        return WiFiNetworkIdentity(ssidData: bytes, name: name)
    }
}

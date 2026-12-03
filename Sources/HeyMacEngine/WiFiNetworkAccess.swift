import CoreLocation
import CoreWLAN

/// Reads only the currently associated network name. CoreWLAN returns nil when
/// Location Services is disabled, Hey Mac lacks authorization, or Wi-Fi is absent.
public enum WiFiNetworkAccess {
    private static let locationManager = CLLocationManager()

    public static var locationAuthorized: Bool {
        let status = locationManager.authorizationStatus
        return status == .authorizedAlways
    }

    public static func currentSSID() -> String? {
        guard locationAuthorized else { return nil }
        return CWWiFiClient.shared().interface()?.ssid()
    }
}

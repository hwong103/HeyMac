kind: advisory
base_sha: 6ae828e5b2c82736cc7caa3b930ed2eb02b89867
head_sha: implementation review before commit

Design advice from a read-only review:

- Use CoreWLAN's shared client and default interface, returning nil when SSID cannot be read. Fail closed only when the setting is enabled; keep the feature off by default.
- Request macOS Location Services authorization explicitly from Settings, retain the `CLLocationManager`, and do not request continuous location updates. The current SDK header says the SSID is unavailable unless Location Services is enabled and the app is authorized. `requestWhenInUseAuthorization` requires `NSLocationWhenInUseUsageDescription`; include a localized permission description.
- Recheck eligibility before camera acquisition, during frame matching, immediately before password submission, and for each injected key. A network change that interrupts a partial password must not allow a new attempt in the same lock episode.
- The original camera path can start before it reaches the first `keepGoing` callback. Add a guard immediately before `camera.start()` so a lost allow-list match while waiting for the camera does not start capture.
- SSIDs are spoofable and a sampled check is not atomic. Describe it as a convenience exposure boundary, not authentication. Disconnection or a transition that occurs entirely between samples cannot be observed.

The implementation follows the above; `FaceVerifier` checks before camera acquisition, while the lock-screen unlocker checks throughout matching and password typing. CoreWLAN and CoreLocation are system frameworks; no network calls or dependencies were added.

Reference: Apple SDK `CWInterface.h` in the installed macOS SDK; [Apple Core Location authorization guide](https://developer.apple.com/documentation/corelocation/requesting-authorization-to-use-location-services).

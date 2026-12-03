# Correctness review

- Reviewed head: `2a8ba7b85cdbfd633b5c640bc04067528659ea75`
- Review was read-only and independent of implementation.

## Findings

1. **P1 — stale “Allow This Network” click.** The selected SSID could change between displaying the network and clicking the button, causing a different network to be added. Fixed by passing the displayed raw network identity and atomically comparing it with a fresh CoreWLAN read before adding.
2. **P2 — camera startup after network loss.** Camera discovery/re-enumeration could continue for up to three seconds after the Wi-Fi policy denied continuation. Fixed by checking the continuation predicate through discovery retries and immediately before `startRunning()`; `FaceVerifier` propagates cancellation.
3. **P2 — SSID display decoding is not identity.** A decoded string may not round-trip the actual SSID bytes. Fixed by persisting and comparing `ssidData`; the name is display-only.
4. **P3 — restriction-off copy looked like lookup failure.** Fixed with explanatory opt-in copy and no “No Wi-Fi network” message while disabled.
5. **P3 — idle Wi-Fi status could mask App Lock warning.** Fixed by prioritizing App Lock warning and showing the Wi-Fi block when it is relevant.
6. **Test gap — network change before matcher continuation.** Added a test changing networks before the continuation callback and asserting it returns false, followed by a retry after returning to the allowed network.
7. Avoid constructing another `CLLocationManager` on the detached engine thread. The engine now reads the protected CoreWLAN SSID bytes; the existing MainActor app model owns explicit permission UI/status.

## Closure

Fix commit and independent closure review are pending.

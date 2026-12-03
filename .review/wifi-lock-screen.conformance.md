# Conformance review

- Reviewed head: `2a8ba7b85cdbfd633b5c640bc04067528659ea75`
- Review was read-only.

## Finding and disposition

The reviewer reported a blocker that the implementation requested macOS Location Services “When In Use” authorization rather than “Always.” This is not applicable on macOS: Apple's authorization guide says When In Use and Always are functionally equivalent on macOS because apps continue running in the background and are always considered in use. The SDK marks `authorizedWhenInUse` unavailable on macOS and `requestWhenInUseAuthorization()` maps to the macOS authorization flow. CoreWLAN independently returns no SSID unless Location Services is available and the app is authorized.

We therefore retain the explicit When In Use request and its localized purpose string. No Always purpose string or broader authorization request was added.

Sources: [Apple Core Location authorization guide](https://developer.apple.com/documentation/corelocation/requesting-authorization-to-use-location-services); installed macOS SDK `CoreWLAN/CWInterface.h`.

## Closure

Disposition rechecked during closure review pending.

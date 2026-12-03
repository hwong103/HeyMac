<!-- review-ready
status: review-complete
base_sha: 6ae828e5b2c82736cc7caa3b930ed2eb02b89867
head_sha: 6684502a250f90c4198a14039861637f7c4a08d7
verification: pass
ui_verification: pass
simplify: pass
advisor: complete .review/wifi-lock-screen.advisor.md
correctness: complete .review/wifi-lock-screen.correctness.md
conformance: complete .review/wifi-lock-screen.conformance.md
closure: pending
closure_sha: pending
ci: not run (no PR)
ci_evidence: n/a
rounds: 1
-->

## Change

- Intent: Limit automatic Lock Screen face unlocking to user-selected Wi-Fi network names.
- User-visible requirement: Default off; Settings can add the current network, remove saved networks, and explain permission and SSID spoofing limitations. When on, face scan and password typing are denied unless the current SSID is readable and exactly listed.
- Highest-cost failure: Typing the saved Mac password while the computer is connected to an unapproved network, or continuing a partial password after the network changes.
- Worktree: `/private/tmp/heymac-wifi-lock-screen`
- Branch: `feat/wifi-restricted-lock-unlock`
- Base: `6ae828e5b2c82736cc7caa3b930ed2eb02b89867`
- Head: `6684502a250f90c4198a14039861637f7c4a08d7`
- Baseline: clean `main`; `swift test` passed before edits.

## Review lanes

- Advisory: `.review/wifi-lock-screen.advisor.md`
- Correctness: `.review/wifi-lock-screen.correctness.md`
- Conformance: `.review/wifi-lock-screen.conformance.md`
- Closure: pending

## Verification

- Commands: `swift test --filter HeyMacEngineTests` passed (75 tests); `swift test` passed (full package, including 24 app tests); `swift build` passed; `git diff --check` passed; `./scripts/build-app.sh 1.0.10` passed (signature verification and app self-check).
- Browser flow: skipped (native SwiftUI macOS settings, not a browser flow)
- UI screenshot verification: pass
- Simplify: reviewed source diff; no additional scope beyond race fixes, byte-exact identity, correct status precedence, and regression coverage.
- CI: not run; no PR pushed.

## Findings

| ID | Severity | Requirement | Status | Evidence |
| --- | --- | --- | --- | --- |
| C1 | P1 | Add-network action must not save a different network than displayed | Fixed | Compare displayed identity against a fresh CoreWLAN SSID byte identity before persistence. |
| C2 | P2 | Wi-Fi loss must cancel camera startup/re-enumeration | Fixed | Continuation checked during retries and immediately before session start; FaceVerifier cancellation test passes. |
| C3 | P2 | SSID display decoding must not define identity | Fixed | Persist and compare raw `ssidData`; display name only for UI. |
| C4 | P3 | Restriction-off state must not look like Wi-Fi lookup failure | Fixed | Settings shows opt-in explanation and hides current-network row while disabled. |
| C5 | P3 | Wi-Fi idle status must not mask App Lock warning | Fixed | App Lock warning takes precedence; regression test passes. |
| C6 | Test | Check network changes before matcher continuation | Fixed | Regression test asserts continuation false and recovery after returning home. |
| C7 | Review | Avoid CoreLocation manager on detached engine thread | Fixed | MainActor AppModel owns permission state; engine reads protected CoreWLAN SSID. |
| C8 | Review | Use macOS authorization model | Disputed / not applicable | Apple documents When In Use and Always as functionally equivalent on macOS; retain narrow request and localized purpose string. |

## Handoff

- Where: local feature worktree
- Head SHA: `6684502a250f90c4198a14039861637f7c4a08d7`
- Checks observed: pending
- PR body: not created (no push authorization in this turn)
- Review comments: none
- Waiting on: independent closure review and target Mac runtime verification
- Next action: review commit; push/open PR only with explicit authorization.

## Test design

- `lockScreenWiFiPolicyFailsClosedAndUsesExactAllowedNames`: protects the persisted opt-in policy contract (default off; enabled with empty/nil/unlisted values denies; exact listed name allows). Regression: a default accidentally changes to enabled, an empty list grants access, or Unicode/case normalization admits another SSID. Existing tests did not cover Wi-Fi policy. The production `EngineSettings` seam is the owner; no test-only production export was added.
- `disallowedOrUnknownWiFiPreventsCameraScan`: protects the lock-screen unlocker's observable scan boundary. Regression: a camera matcher starts with SSID unavailable or outside the list. Existing lock-screen tests only cover lock/display/permission state.
- `networkChangeDuringScanCancelsBeforePasswordTyping`: protects a live network change between scan eligibility and match completion. Regression: a completed frame match submits the password after switching to an unlisted network.
- `networkChangeDuringTypingStopsFurtherPasswordCharacters`: protects per-character cancellation and the once-per-lock latch after partial typing. Regression: password tail or Return continues after leaving the allowed network.
- `networkCanOnlyBeAllowedIfItStillMatchesTheDisplayedIdentity`: protects against a network transition between display and click. Regression: a stale button click enrolls a different SSID.
- `cancellationDuringCameraStartupDoesNotStartCapture`: protects against starting the camera when eligibility changes during acquisition. Regression: camera LED comes on after network policy cancels startup.
- `allowedWiFiNetworkIdentityPersistsAcrossSettingsInstances`: protects exact SSID bytes across app settings reloads. Regression: display decoding changes identity.
- `wifiRestrictedLockScreenDoesNotReportReadyOutsideAllowedNetwork`: protects user-visible status and system-auth fallback. Regression: Settings/menu says Ready when face unlock is blocked by the configured network policy.

## Verification

- Focused engine tests: `swift test --filter HeyMacEngineTests` passed through unlazy gate G2; latest reverify exit 0.
- Full suite: `swift test` passed through G3; latest reverify exit 0 (core, engine, and app targets).
- Build: `swift build` passed through G4; latest reverify exit 0.
- Diff: `git diff --check` passed through G5.
- App package: `./scripts/build-app.sh 1.0.10` passed through G8; packaged app signature verified, `HeyMac --self-check` passed, and package verification confirmed the new location usage string.
- UI render/inspection: `swift run HeyMac --render-ui /tmp/heymac-wifi-ui` generated 144 PNGs; screenshots were separately inspected at 640×480, 900×640, and 1000×760, including the blocked state in Settings and menu.
- Target MBP runtime: blocked; it is offline. Location authorization prompt and real Wi-Fi transition behavior remain unverified on that device.

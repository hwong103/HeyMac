<!-- review-ready
status: review-complete
base_sha: 6ae828e5b2c82736cc7caa3b930ed2eb02b89867
head_sha: pending
verification: pending
ui_verification: pending
simplify: pending
advisor: complete .review/wifi-lock-screen.advisor.md
correctness: pending
conformance: pending
closure: pending
closure_sha: pending
ci: pending
ci_evidence: pending
rounds: 1
-->

## Change

- Intent: Limit automatic Lock Screen face unlocking to user-selected Wi-Fi network names.
- User-visible requirement: Default off; Settings can add the current network, remove saved networks, and explain permission and SSID spoofing limitations. When on, face scan and password typing are denied unless the current SSID is readable and exactly listed.
- Highest-cost failure: Typing the saved Mac password while the computer is connected to an unapproved network, or continuing a partial password after the network changes.
- Worktree: `/private/tmp/heymac-wifi-lock-screen`
- Branch: `feat/wifi-restricted-lock-unlock`
- Base: `6ae828e5b2c82736cc7caa3b930ed2eb02b89867`
- Head: pending
- Baseline: clean `main`; `swift test` passed before edits.

## Review lanes

- Advisory: `.review/wifi-lock-screen.advisor.md`
- Correctness: `.review/wifi-lock-screen.correctness.md`
- Conformance: `.review/wifi-lock-screen.conformance.md`
- Closure: pending

## Verification

- Commands: pending
- Browser flow: skipped (native SwiftUI macOS settings, not a browser flow)
- UI screenshot verification: pending
- Simplify: pending
- CI: not run; no PR pushed.

## Findings

| ID | Severity | Requirement | Status | Evidence |
| --- | --- | --- | --- | --- |
| None | | | | |

## Handoff

- Where: local feature worktree
- Head SHA: pending
- Checks observed: pending
- PR body: not created (no push authorization in this turn)
- Review comments: none
- Waiting on: target Mac runtime verification
- Next action: review commit; push/open PR only with explicit authorization.

## Test design

- `lockScreenWiFiPolicyFailsClosedAndUsesExactAllowedNames`: protects the persisted opt-in policy contract (default off; enabled with empty/nil/unlisted values denies; exact listed name allows). Regression: a default accidentally changes to enabled, an empty list grants access, or Unicode/case normalization admits another SSID. Existing tests did not cover Wi-Fi policy. The production `EngineSettings` seam is the owner; no test-only production export was added.
- `disallowedOrUnknownWiFiPreventsCameraScan`: protects the lock-screen unlocker's observable scan boundary. Regression: a camera matcher starts with SSID unavailable or outside the list. Existing lock-screen tests only cover lock/display/permission state.
- `networkChangeDuringScanCancelsBeforePasswordTyping`: protects a live network change between scan eligibility and match completion. Regression: a completed frame match submits the password after switching to an unlisted network.
- `networkChangeDuringTypingStopsFurtherPasswordCharacters`: protects per-character cancellation and the once-per-lock latch after partial typing. Regression: password tail or Return continues after leaving the allowed network.
- `wifiRestrictedLockScreenDoesNotReportReadyOutsideAllowedNetwork`: protects user-visible status and system-auth fallback. Regression: Settings/menu says Ready when face unlock is blocked by the configured network policy.

## Verification

- Focused engine tests: `swift test --filter HeyMacEngineTests` passed through unlazy gate G2; latest reverify exit 0.
- Full suite: `swift test` passed through G3; latest reverify exit 0 (core, engine, and app targets).
- Build: `swift build` passed through G4; latest reverify exit 0.
- Diff: `git diff --check` passed through G5.
- App package: `./scripts/build-app.sh 1.0.10` passed through G8; packaged app signature verified, `HeyMac --self-check` passed, and package verification confirmed the new location usage string.
- UI render/inspection: `swift run HeyMac --render-ui /tmp/heymac-wifi-ui` generated 144 PNGs; screenshots were separately inspected at 640×480, 900×640, and 1000×760, including the blocked state in Settings and menu.
- Target MBP runtime: blocked; it is offline. Location authorization prompt and real Wi-Fi transition behavior remain unverified on that device.

# PR review ledger: camera lifecycle

<!-- review-ready
status: review-complete
base_sha: 8c36507cfc1a5d8cd0bd8233eb13257b0aa1be1f
head_sha: 76c5de62479ecf0c3cde7b9abfd2f86c37634358
verification: pass (swift build; swift test -q: 147 tests passed; ./scripts/build-local-app.sh: pass, ad-hoc signed; ZIP extraction and deep signature verification passed)
ui_verification: blocked (no camera on the build Mac mini; MacBook Pro Tailscale node unavailable)
simplify: skipped (bug fix; recovery helper is the production retry controller)
advisor: complete .review/camera-lifecycle.advisor.md (native Sol fallback after Command Code Kimi insufficient-credit failure)
correctness: complete .review/camera-lifecycle.correctness.md
conformance: complete .review/camera-lifecycle.conformance.md
closure: complete .review/camera-lifecycle.closure.md
closure_sha: 76c5de62479ecf0c3cde7b9abfd2f86c37634358
ci: not-configured
ci_evidence: gh workflow list: no workflows (only the upstream drift workflow is configured; no PR build/test workflow)
rounds: 2
-->

## Change

- Intent: recover camera preview, enrollment, and verification when AVFoundation retains a stale device connection.
- User-visible requirement: Test Face Recognition and face scans restart camera capture after time, sleep, clamshell use, or webcam reconnect, with App Lock startup constrained by its verification deadline.
- Highest-cost failure: the app shows “Camera off” indefinitely, retries too slowly, or reports a normal local timeout as cancellation and skips recovery.
- Worktree: `/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac`
- Branch: `fix/camera-stays-available`
- Base: `8c36507cfc1a5d8cd0bd8233eb13257b0aa1be1f`
- Original reviewed head: `118685dc0d99efdc3f333759ff94d0d723ed41f4`
- Current head: `76c5de62479ecf0c3cde7b9abfd2f86c37634358`
- Baseline: `swift build` and `swift test` passed before this camera recovery change.

## Review lanes

- Advisory: complete (native Sol advice after Command Code Kimi quota failure)
- Correctness: `.review/camera-lifecycle.correctness.md`
- Conformance: `.review/camera-lifecycle.conformance.md`
- Closure: `.review/camera-lifecycle.closure.md`, inspected `118685d..76c5de6`

## Verification

- `swift build`: pass
- `swift test -q`: 147 tests passed (80 engine, 42 pipeline, 25 app)
- `swift test --filter CameraLifecycleTests`: 3 recovery tests passed
- `./scripts/build-local-app.sh`: pass; signed app bundle self-check and deep verification pass, arm64 binary confirmed
- `ditto -x -k dist/HeyMac-arm64.zip /tmp/heymac-final-zip-check` and `codesign --verify --deep --strict --verbose=2 /tmp/heymac-final-zip-check/HeyMac.app`: pass
- Browser flow: skipped (native macOS app)
- Device runtime: blocked (build Mac mini has no attached camera; MacBook Pro Tailscale node is offline)
- Simplify: skipped (bug fix; helper is the production retry state machine)
- CI: not configured (GitHub exposes only the upstream drift workflow; no PR build/test workflow)

## Findings

| ID | Severity | Requirement | Status | Evidence |
| --- | --- | --- | --- | --- |
| F1 | P2 | Local first-frame timeout must trigger one retry rather than cancellation | met | test: `swift test --filter CameraLifecycleTests`; fresh closure review at `.review/camera-lifecycle.closure.md` |
| F2 | P2 | Local discovery timeout must report no camera unless caller cancellation/deadline takes precedence | met | test: `swift test --filter CameraLifecycleTests`; fresh closure review at `.review/camera-lifecycle.closure.md` |
| F3 | P2 | Retry must respect the App Lock deadline | met | test: `swift test --filter CameraLifecycleTests`; full suite passes |

## Handoff

- PR body: pending
- Review comments: none (PR not open)
- Current local verification: build, all 147 tests, arm64 bundle, ZIP round-trip, and deep signature checks pass. Ad-hoc signing means TCC permissions may need reapproval after update.
- Next: rebuild and verify the arm64 package, push topic branch, open PR, confirm CI, merge under repository release authorization, then publish 1.0.13 using the repository preflight.

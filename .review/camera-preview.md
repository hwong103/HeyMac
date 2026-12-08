# PR review ledger: camera-preview

<!-- review-ready
status: review-complete
base_sha: ec7c921f2f8f60d93fdcbcd936b7bb1a3d918fc3
head_sha: 32dddcaa0b459c13076141c1d21088f05600dce3
verification: pass (swift build; swift test: 77 engine, 42 core, 25 app; git diff --check)
ui_verification: blocked (native macOS camera unavailable on this host; setup screenshots inspected)
simplify: pass (ownership reduced to one CameraPreview and no worker-side preview restart)
advisor: complete .review/camera-preview.advisor.md
correctness: complete .review/camera-preview.correctness.md
conformance: complete .review/camera-preview.conformance.md
closure: not-needed (no blocking findings)
closure_sha: not-needed
ci: pending
ci_evidence: pending
rounds: 1
-->

## Change

- Intent: Make Settings face testing start a visible camera preview and preserve single-owner capture.
- User-visible requirement: Opening Test Face Recognition starts the camera; the preview remains stable through worker handoff and screenshot reports actionable errors.
- Highest-cost failure: Preview and worker both own the shared AVCaptureSession, causing stale ownership, a stopped worker camera, or teardown restarting the camera.
- Worktree: /Users/henrywong/.codex/worktrees/camera-settings-preview-release/HeyMac
- Branch: fix/settings-camera-preview
- Base: ec7c921f2f8f60d93fdcbcd936b7bb1a3d918fc3
- Baseline: swift build and swift test passed at base.
- Head: dec1c98ee7d1a02d9d7e70cd5aeec9e16220984c

## Review lanes

- Advisory: `/tmp/camera-design-review.md`
- Correctness: `.review/camera-preview.correctness.md`
- Conformance: `.review/camera-preview.conformance.md`
- Closure: not needed

## Verification

- Commands: `swift build`; `swift test`; `git diff --check`; focused ownership regression
- Browser flow: not applicable; native macOS UI.
- Simplify: `pass (one shared-camera owner; worker handoff tested)`
- CI: pending

## Findings

| ID | Severity | Requirement | Status | Evidence |
| --- | --- | --- | --- | --- |
| F1 | high | Preview must not compete with worker capture | met | test: `cameraPreviewOwnershipStopsWithoutTakingAnotherOwner`; worker-side preview restart removed |
| F2 | high | Failed preview start must not stop another owner | met | test: `cameraPreviewOwnershipStopsWithoutTakingAnotherOwner` |
| F3 | medium | Camera startup must not run on main actor | met | preview is a detached task and polls frames on main |
| F4 | medium | Enrollment errors must be visible | met | `setPreviewError` routes to `enrollHint` on enrollment |
| F5 | medium | Full flow regression coverage | met | test: `cancelledPreviewStartReleasesOwnedCamera`; live hardware remains unverified |

## Handoff

- Where: worktree above
- Head SHA: dec1c98ee7d1a02d9d7e70cd5aeec9e16220984c
- Checks observed: build and full test suite pass
- PR body: pending
- Review comments: pending
- Waiting on: live MBP camera validation; release checks
- Next action: commit, review exact head, open PR, merge, publish 1.0.12

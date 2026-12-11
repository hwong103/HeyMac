# Gates: Camera lifecycle recovery

OWNS: Sources/HeyMacEngine/CameraCapture.swift, Tests/HeyMacEngineTests/CameraLifecycleTests.swift, Sources/HeyMacApp/Setup/SetupFlow.swift, AGENTS.md, release-notes/*, packaging/Info.plist, .review/**

Scope: Keep on-demand camera capture recoverable across repeated sessions and device reconnects, then verify and publish the fix for the existing updater.

- [x] G1: the production startup recovery controller proves retry success, retry exhaustion cleanup, and fresh later starts
  CHECK: swift test --filter CameraLifecycleTests && echo 'production startup recovery tests passed'
  EXPECT: production startup recovery tests passed
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac/.review; path=c586d9155bfa/27 entries; output=[11 / 31] HeyMacEngine | Build complete! (0.65 sec.)

- [x] G2: startup honors the caller's deadline and the full Swift package builds and tests without failures
  CHECK: swift build && swift test && echo 'full Swift package verification passed'
  EXPECT: full Swift package verification passed
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac/.review; path=c586d9155bfa/27 entries; output=[4 / 28] | Build complete! (0.35 sec.)

- [x] G3: the local arm64 app package and ZIP pass bundle verification
  CHECK: ./scripts/build-local-app.sh && codesign --verify --deep --strict --verbose=2 dist/HeyMac.app && echo 'signed arm64 app package verified'
  EXPECT: signed arm64 app package verified
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac; path=c586d9155bfa/27 entries; output=dist/HeyMac.app: valid on disk | dist/HeyMac.app: satisfies its Designated Requirement

- [x] G4: independent review findings are closed and no PR CI is configured
  EVIDENCE: correctness and conformance findings closed by fresh review; `gh workflow list` reports only the upstream drift workflow, with no PR build/test checks.

- [ ] G5: version 1.0.13 is published with a valid appcast and release artifacts
  EVIDENCE: pending

- [ ] G6: the installed camera recovery flow is verified on the MacBook Pro
  EVIDENCE: pending

ABANDON: G6 MacBook Pro runtime verification is unavailable because its Tailscale node key has expired; user can test the published update after reauthorizing the device.

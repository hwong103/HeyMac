# Gates: Wi-Fi restricted Lock Screen unlock

OWNS: Sources/HeyMacEngine/**, Sources/HeyMacApp/App/**, Sources/HeyMacApp/Settings/SettingsView.swift, Tests/HeyMacEngineTests/**, Tests/HeyMacAppTests/**, packaging/Info.plist, packaging/en.lproj/InfoPlist.strings, scripts/verify-app.sh, .review/**

Scope: Add an opt-in current Wi-Fi SSID allow-list to Lock Screen face unlock, with permission-aware UI and fail-closed rechecks.

- [x] G1: Baseline is the clean current fork main; baseline suite passed before implementation.
  EVIDENCE: `/private/tmp/heymac-wifi-lock-screen`, branch `feat/wifi-restricted-lock-unlock`, base `6ae828e5b2c82736cc7caa3b930ed2eb02b89867`; `git status --short --branch` was clean on `main`; baseline `swift test` passed before edits (build complete; engine, core, and app test targets all passed).

- [x] G2: Focused engine regression suite passes (including the added raw SSID identity, stale UI click, camera-start cancellation, and mid-scan Wi-Fi transitions).
  CHECK: swift test --filter HeyMacEngineTests
  EXPECT: passed after
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/private/tmp/heymac-wifi-lock-screen; path=d064d239c91e/27 entries; output=[3 / 27] | Build complete! (0.35 sec.)

- [x] G3: Full package tests pass after review fixes.
  CHECK: swift test
  EXPECT: passed after
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/private/tmp/heymac-wifi-lock-screen; path=d064d239c91e/27 entries; output=[1 / 1] | Build complete! (0.21 sec.)

- [x] G4: Full package builds after review fixes.
  CHECK: swift build
  EXPECT: Build complete!
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/private/tmp/heymac-wifi-lock-screen; path=d064d239c91e/27 entries; output=[3 / 11] | Build complete! (0.45 sec.)

- [x] G5: Diff has no whitespace errors.
  CHECK: git diff --check && echo DIFF_CHECK_PASSED
  EXPECT: DIFF_CHECK_PASSED
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/private/tmp/heymac-wifi-lock-screen; path=d064d239c91e/27 entries; output=DIFF_CHECK_PASSED

- [x] G8: Packaged app includes the Location Services purpose strings and passes app verification/self-check after review fixes.
  CHECK: ./scripts/build-app.sh 1.0.10
  EXPECT: OK: /private/tmp/heymac-wifi-lock-screen/dist/HeyMac.app
  CWD: ..
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/private/tmp/heymac-wifi-lock-screen; path=d064d239c91e/27 entries; output=note: signed ad-hoc. Run scripts/create-signing-identity.sh once so permissions survive app updates. | hdiutil: WARNING: 'hdiutil create -volname -format ...' is deprecated. Please use 'diskutil image create from/blank --volumeName --format

- [x] G6: Lock Screen settings remain usable at compact and standard desktop sizes, including restriction controls and explanatory copy.
  EVIDENCE: `swift run HeyMac --render-ui /tmp/heymac-wifi-ui` generated 144 native UI screenshots. Visual inspection of `settings-lockscreen-640x480-light.png`, `settings-lockscreen-900x640-light.png`, `settings-lockscreen-1000x760-light.png`, `state-wifi-restricted-lockscreen-900x640-light.png`, and `state-wifi-restricted-menu-302x364-light.png` confirmed readable, scrollable settings and visible blocked state. Interaction/render command and screenshot inspection were separate.

- [ ] G7: Live Location authorization and Wi-Fi switching behavior verified on the MacBook Pro.
  EVIDENCE: blocked: MBP is offline/unavailable; requires user-side runtime verification after update installation.

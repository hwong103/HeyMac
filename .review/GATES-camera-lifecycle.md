# Gates: Camera lifecycle recovery

OWNS: Sources/HeyMacEngine/CameraCapture.swift, Tests/HeyMacEngineTests/CameraLifecycleTests.swift, Sources/HeyMacApp/Setup/SetupFlow.swift, AGENTS.md, release-notes/*, packaging/Info.plist, .review/**

Scope: Keep on-demand camera capture recoverable across repeated sessions and device reconnects, then verify and publish the fix for the existing updater.

- [ ] G1: camera lifecycle and selection tests pass
  CHECK: swift test --filter 'CameraLifecycleTests|CameraPreviewTests|EngineSettingsTests' && echo 'camera lifecycle tests passed'
  EXPECT: camera lifecycle tests passed
  CWD: ..
  EVIDENCE: pending

- [ ] G2: the complete Swift package builds and tests without failures
  CHECK: swift build && swift test && echo 'full Swift package verification passed'
  EXPECT: full Swift package verification passed
  CWD: ..
  EVIDENCE: pending

- [ ] G3: the local arm64 app package is signed and passes bundle verification
  CHECK: ./scripts/build-local-app.sh && codesign --verify --deep --strict --verbose=2 dist/HeyMac.app && echo 'signed arm64 app package verified'
  EXPECT: signed arm64 app package verified
  CWD: ..
  EVIDENCE: pending

- [ ] G4: camera lifecycle requirements are explicit in repository instructions
  CHECK: node -e 'const s=require("fs").readFileSync("AGENTS.md","utf8"); if(!s.includes("repeated start/stop")||!s.includes("first-frame timeout"))process.exit(1); console.log("camera lifecycle instruction verified")'
  EXPECT: camera lifecycle instruction verified
  CWD: ..
  EVIDENCE: pending

- [ ] G5: an installed release can be checked on the MacBook Pro when its Tailscale node is reauthorized
  EVIDENCE: pending

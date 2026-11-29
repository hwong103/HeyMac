# Gates: Fork Sparkle updater

OWNS: packaging/Info.plist, scripts/release.sh, scripts/build-local-app.sh, scripts/create-sparkle-key.sh, scripts/sign-sparkle-update.sh, scripts/sparkle-keychain.swift, scripts/verify-sparkle-signing.sh, GATES.md

Scope: configure Sparkle to accept updates published by hwong103/HeyMac, with a fork-specific signing key held in the login Keychain, and rebuild the local transfer artifact.

- [x] G1: fork-specific update signing key is stored in login Keychain and passes Sparkle sign/verify
  CHECK: ./scripts/create-sparkle-key.sh && ./scripts/verify-sparkle-signing.sh
  EXPECT: fork Sparkle signing verification passed
  EVIDENCE: PASS via escalated gate-check on 2026-11-30; exit 0. Temporary payload signature passed both CryptoKit public-key verification and Sparkle `sign_update --verify`; private seed remained in login Keychain.

- [x] G2: feed, embedded public key, and release destination all target the fork
  CHECK: node -e 'const fs=require("fs"),cp=require("child_process"); const u=cp.execFileSync("/usr/libexec/PlistBuddy",["-c","Print :SUFeedURL","packaging/Info.plist"],{encoding:"utf8"}).trim(); const k=cp.execFileSync("swift",["-module-cache-path",".build/sparkle-module-cache","scripts/sparkle-keychain.swift","public"],{encoding:"utf8"}).trim(); const p=cp.execFileSync("/usr/libexec/PlistBuddy",["-c","Print :SUPublicEDKey","packaging/Info.plist"],{encoding:"utf8"}).trim(); const s=fs.readFileSync("scripts/release.sh","utf8"); if(u!=="https://github.com/hwong103/HeyMac/releases/latest/download/appcast.xml"||k!==p||!s.includes("REPO=\"hwong103/HeyMac\"")||!s.includes("sign-sparkle-update.sh"))process.exit(1); console.log("fork updater config verified")'
  EXPECT: fork updater config verified
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac; path=d064d239c91e/27 entries; output=fork updater config verified

- [x] G3: arm64 app and transfer ZIP rebuild with a valid bundle signature
  CHECK: ./scripts/build-local-app.sh && codesign --verify --deep --strict dist/HeyMac.app && file dist/HeyMac.app/Contents/MacOS/HeyMac | rg -q 'arm64' && echo 'arm64 updater artifact verified'
  EXPECT: arm64 updater artifact verified
  EVIDENCE: exit=0; shell=/bin/sh; cwd=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac; path=d064d239c91e/27 entries; output=/Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac/dist/HeyMac.app: valid on disk | /Users/henrywong/Documents/Codex/2026-11-30-you-are-setting-up-and-modifying/HeyMac/dist/HeyMac.app: satisfies its Designat

- [x] G4: no push or release publish occurred during the updater change
  EVIDENCE: review confirms no `git push` or `gh release create` command was run; release.sh was edited only and not invoked.


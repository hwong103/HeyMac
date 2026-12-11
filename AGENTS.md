# Hey Mac repository instructions

## Release authorization

For this repository, when the user asks to create a new version or release Hey Mac, that request authorizes the complete delivery: prepare and verify the change, push its topic branch, open a pull request, complete the available independent review and checks, merge when they pass, and publish the versioned GitHub release and Sparkle appcast. Do not pause to ask separately whether to merge or publish.

From the merged `main` checkout that will be released, run this fail-fast preflight before publishing:

```sh
set -euo pipefail
swift build
keychain_public_key="$(swift -module-cache-path .build/sparkle-module-cache scripts/sparkle-keychain.swift public)"
configured_public_key="$(plutil -extract SUPublicEDKey raw packaging/Info.plist)"
[[ -n "$keychain_public_key" && -n "$configured_public_key" ]] || { printf '%s\n' 'Sparkle public keys are missing' >&2; exit 1; }
[[ "$keychain_public_key" == "$configured_public_key" ]] || { printf '%s\n' 'Sparkle public keys do not match' >&2; exit 1; }
scripts/verify-sparkle-signing.sh
scripts/release.sh VERSION
scripts/release.sh VERSION --publish
```

The first release-script run is the build preflight; publish only if it succeeds, using the same merged commit and versioned release notes. Confirm the published tag, DMG, and appcast, and report any ad-hoc code-signing or permission-reset risk clearly.

Stop and report the specific blocker if a required check or review fails, the Sparkle signing key is missing or mismatched, the version tag already exists, or another external condition makes a safe release impossible. Do not represent unavailable device testing as passed; finish all other authorized checks and state the remaining gap.

## Camera lifecycle checks

Changes that touch camera discovery, preview, enrollment, verification capture, sleep/wake handling, or clamshell support must preserve these requirements:

- Rebuild the capture input and output for every start so a camera that re-enumerates after sleep, dock wake, or reconnect cannot leave a stale no-frame session.
- Wait for a real first frame with a bounded first-frame timeout. If no frame arrives, rebuild once and retry before surfacing an actionable camera error.
- Include a regression test for repeated start/stop and recovery after a failed camera start.
- Report a build-only pass as local verification, not proof that the camera works on the target MacBook Pro.

<!-- repo-guardrails:start -->
## Delivery workflow

Delivery uses a topic branch and pull request for the default branch main.

1. Fetch the current default branch before editing.
2. Create a `feat/`, `fix/`, or `chore/` branch for the change.
3. Run the repository's verification commands before publishing.
4. Push the topic branch and open a pull request with runtime and visual evidence where applicable.
5. Wait for checks and user approval, then merge through GitHub.

The pre-push hook rejects local pushes to main. GitHub PR merges use the reviewed commit and remain available.
<!-- repo-guardrails:end -->

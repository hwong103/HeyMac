kind: correctness
base_sha: 8c36507cfc1a5d8cd0bd8233eb13257b0aa1be1f
head_sha: 118685dc0d99efdc3f333759ff94d0d723ed41f4

Confirmed blocking bug at CameraCapture.swift:229–241. `while` checks per-attempt timeout, then `shouldContinue`/frame read can cross the timeout before `remaining` is computed. `guard remaining > 0` then throws `.captureCancelled` even when only the per-attempt 2s window expired and the caller has time, so CameraStartupRecovery skips its one retry. Break into the post-loop classification on nonpositive remaining, which distinguishes caller cancel/deadline from `.firstFrameTimedOut`. The analogous discovery guard also mislabels its own 3s expiry as cancellation; break into its existing final `.noCameraDevice` classification there.

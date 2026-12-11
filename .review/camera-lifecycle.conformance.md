kind: conformance
base_sha: 8c36507cfc1a5d8cd0bd8233eb13257b0aa1be1f
head_sha: 118685dc0d99efdc3f333759ff94d0d723ed41f4

At 118685d CameraCapture.swift:229–236: if the local 2s first-frame deadline expires between loop-condition and second uptime read (for instance preemption), `remaining <= 0` throws `.captureCancelled`. Recovery retries only `.firstFrameTimedOut`, so it can skip the required retry and surface a misleading cancellation. Break to the local timeout classification while the caller is still active. The same issue at 212–219 misclassifies local device enumeration expiry; when the caller remains active, return `.noCameraDevice` instead.

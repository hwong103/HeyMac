kind: closure
base_sha: 118685dc0d99efdc3f333759ff94d0d723ed41f4
head_sha: 76c5de62479ecf0c3cde7b9abfd2f86c37634358

- First-frame timeout — closed. When the local deadline expires between clock reads, the loop exits to the final classification. An active caller receives `firstFrameTimedOut`, which triggers the single retry. Caller cancellation or deadline expiry still suppresses the retry. See Sources/HeyMacEngine/CameraCapture.swift:235.
- Device discovery timeout — closed. The same boundary now returns `noCameraDevice` when the caller is still active, and `captureCancelled` when its deadline or cancellation takes precedence. See Sources/HeyMacEngine/CameraCapture.swift:217.

The tests cover retry, cleanup, and caller deadline behavior at the production recovery controller. The exact polling boundary was verified by code inspection. No new blocking findings in the fix diff.

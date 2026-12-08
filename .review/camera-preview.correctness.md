kind: correctness
base_sha: ec7c921f2f8f60d93fdcbcd936b7bb1a3d918fc3
head_sha: cf3c55d7c3b05d42de824d47426f2c119cde9e87

No blocking findings after the startup/teardown ownership redescription. Preview startup is
cancelled and awaited before worker handoff, workers cannot restart a closed view, and preview
start failure releases only capture that this owner began. Remaining gap: live camera hardware
testing is unavailable on this host.

kind: advisor
The smallest safe model is one visible preview owner that holds capture outside a worker.
Stop and await it before Enroller/FaceVerifier starts. Let the worker own the shared camera,
then resume preview only if the setup view remains visible. Start AVCaptureSession off the
main actor and never let a failed preview start stop capture it did not acquire.

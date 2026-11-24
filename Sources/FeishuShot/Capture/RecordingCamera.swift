import AppKit
import AVFoundation
import CoreImage

/// Owns the optional camera session. The screen writer reads the most recent
/// camera frame without waiting on capture hardware or the main thread.
final class RecordingCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "feishushot.camera")
    private let lock = NSLock()
    private var latest: CVPixelBuffer?

    static func start() async throws -> RecordingCamera {
        let camera = RecordingCamera()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            camera.queue.async {
                do {
                    try camera.configure()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        return camera
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(for: .video) else { throw RecordingError.cameraUnavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw RecordingError.cameraUnavailable }
        session.beginConfiguration()
        if session.canSetSessionPreset(.medium) { session.sessionPreset = .medium }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        session.startRunning()
        guard session.isRunning else { throw RecordingError.cameraUnavailable }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.lock.lock()
            self.latest = nil
            self.lock.unlock()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock()
        latest = sampleBuffer.imageBuffer
        lock.unlock()
    }

    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        return layer
    }

    static func insetRect(in bounds: CGRect) -> CGRect {
        let width = max(1, floor(min(bounds.width * 0.3, bounds.height * 0.42)))
        let height = max(1, floor(width * 0.75))
        let margin = min(12, bounds.width * 0.03, bounds.height * 0.03)
        return CGRect(x: bounds.maxX - width - margin, y: bounds.minY + margin, width: width, height: height)
    }

    func composite(over base: CIImage) -> CIImage {
        lock.lock()
        let frame = latest
        lock.unlock()
        guard let frame else { return base }
        let camera = CIImage(cvPixelBuffer: frame).oriented(.upMirrored)
        let inset = Self.insetRect(in: base.extent)
        let scale = max(inset.width / camera.extent.width, inset.height / camera.extent.height)
        let scaled = camera.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let thumbnail = scaled.transformed(by: CGAffineTransform(
            translationX: inset.midX - scaled.extent.midX, y: inset.midY - scaled.extent.midY
        )).cropped(to: inset)
        return thumbnail.composited(over: base)
    }
}

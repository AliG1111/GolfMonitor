import AVFoundation
import SwiftUI
import UIKit

enum CaptureError: LocalizedError {
    case noCamera, cannotConfigure, notAllowed
    var errorDescription: String? {
        switch self {
        case .noCamera: return "No back camera was found."
        case .cannotConfigure: return "The camera could not be set up for slow-motion recording."
        case .notAllowed: return "Camera access is off. Turn it on in Settings › Golf Monitor."
        }
    }
}

/// Slow-motion movie recorder for the front (screen-side) or back camera. All session work runs on `queue`; callbacks arrive on the main queue.
/// `@unchecked Sendable`: mutable state is only touched on `queue`.
final class CameraController: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "golfmonitor.camera")
    private var configured = false
    private var finish: ((Result<URL, Error>) -> Void)?

    /// Sets up the camera at its highest frame rate at up to 1080p, replacing any camera set up before.
    /// Calls back with the frame rate.
    func configure(position: AVCaptureDevice.Position, _ done: @escaping (Result<Double, Error>) -> Void) {
        queue.async {
            let result = Result { try self.configureOnQueue(position) }
            DispatchQueue.main.async { done(result) }
        }
    }

    private func configureOnQueue(_ position: AVCaptureDevice.Position) throws -> Double {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            throw CaptureError.noCamera
        }
        var best: (format: AVCaptureDevice.Format, fps: Double, width: Int32)?
        for f in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard dims.width <= 1920, dims.height <= 1920, dims.width >= 1280 else { continue }
            for r in f.videoSupportedFrameRateRanges {
                if let b = best, r.maxFrameRate < b.fps || (r.maxFrameRate == b.fps && dims.width <= b.width) {
                    continue
                }
                best = (f, r.maxFrameRate, dims.width)
            }
        }
        guard let choice = best else { throw CaptureError.cannotConfigure }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .inputPriority
        for old in session.inputs { session.removeInput(old) }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CaptureError.cannotConfigure }
        session.addInput(input)
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { throw CaptureError.cannotConfigure }
            session.addOutput(output)
        }

        try device.lockForConfiguration()
        device.activeFormat = choice.format
        let duration = CMTime(value: 1, timescale: CMTimeScale(choice.fps.rounded()))
        device.activeVideoMinFrameDuration = duration
        device.activeVideoMaxFrameDuration = duration
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        device.unlockForConfiguration()

        if let c = output.connection(with: .video) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off }
            // Record the true (unmirrored) scene so left and right are real; only the preview is mirrored.
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = false
            }
        }
        configured = true
        return choice.fps
    }

    func start() { queue.async { if self.configured && !self.session.isRunning { self.session.startRunning() } } }
    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    func startRecording(_ done: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            guard !self.output.isRecording else { return }
            self.finish = done
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            self.output.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() { queue.async { if self.output.isRecording { self.output.stopRecording() } } }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // A recording can end with an error and still be complete (e.g. disk nearly full).
        var ok = error == nil
        if let e = error as NSError?, e.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true { ok = true }
        let result: Result<URL, Error> = ok ? .success(url) : .failure(error ?? CaptureError.cannotConfigure)
        queue.async {
            let f = self.finish
            self.finish = nil
            DispatchQueue.main.async { f?(result) }
        }
    }
}

/// Live camera preview, rotated for a portrait screen.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        /// Block observer holding only a weak reference; it lives as long as the view.
        private var observer: NSObjectProtocol?

        /// The preview connection only exists once the session has a camera, so rotate it whenever it may
        /// have been (re)created: on layout, on update and when the session starts running.
        func applyPortrait() {
            if let c = previewLayer?.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
                c.videoRotationAngle = 90
            }
        }

        func watch(_ session: AVCaptureSession) {
            observer = NotificationCenter.default.addObserver(
                forName: AVCaptureSession.didStartRunningNotification, object: session, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyPortrait() }
                }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            applyPortrait()
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer?.session = session
        v.watch(session)
        v.previewLayer?.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    /// Bump this after switching cameras so the new preview connection gets rotated.
    var generation = 0

    func updateUIView(_ v: PreviewUIView, context: Context) {
        v.applyPortrait()
    }
}

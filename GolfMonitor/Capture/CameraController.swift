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
    /// Gives the capture rotation for the current device. Sensor mounting differs between cameras and models
    /// (e.g. the iPhone 17 front camera is upright at 0°, older front cameras at 90°), so never hard-code it.
    private var rotation: AVCaptureDevice.RotationCoordinator?
    /// The camera in use; read on the main queue after `configure` calls back.
    private(set) var device: AVCaptureDevice?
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

        let rc = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        rotation = rc
        self.device = device
        if let c = output.connection(with: .video) {
            let a = rc.videoRotationAngleForHorizonLevelCapture
            if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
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
            if let rc = self.rotation, let c = self.output.connection(with: .video) {
                let a = rc.videoRotationAngleForHorizonLevelCapture
                if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
            }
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

/// Live camera preview, kept upright with a rotation coordinator (the right angle depends on the camera).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// The camera feeding the session; a new value re-creates the rotation coordinator.
    var device: AVCaptureDevice?

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        private var coordinator: AVCaptureDevice.RotationCoordinator?
        private var angleObservation: NSKeyValueObservation?
        /// Block observer holding only a weak reference; it lives as long as the view.
        private var startObserver: NSObjectProtocol?
        private weak var currentDevice: AVCaptureDevice?

        func attach(_ device: AVCaptureDevice?) {
            guard let device, device !== currentDevice, let layer = previewLayer else { applyAngle(); return }
            currentDevice = device
            let rc = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
            coordinator = rc
            angleObservation = rc.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.applyAngle() }
            }
            applyAngle()
        }

        /// The preview connection only exists once the session has a camera, so this runs on layout, on update
        /// and when the session starts.
        func applyAngle() {
            guard let a = coordinator?.videoRotationAngleForHorizonLevelPreview,
                  let c = previewLayer?.connection, c.isVideoRotationAngleSupported(a) else { return }
            if c.videoRotationAngle != a { c.videoRotationAngle = a }
        }

        func watch(_ session: AVCaptureSession) {
            startObserver = NotificationCenter.default.addObserver(
                forName: AVCaptureSession.didStartRunningNotification, object: session, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyAngle() }
                }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            applyAngle()
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer?.session = session
        v.previewLayer?.videoGravity = .resizeAspect
        v.backgroundColor = .black
        v.watch(session)
        v.attach(device)
        return v
    }

    func updateUIView(_ v: PreviewUIView, context: Context) {
        v.attach(device)
    }
}

import AVFoundation
import CoreImage
import ImageIO
import Vision

enum AnalysisError: LocalizedError {
    case noVideoTrack, unreadable, noSwing
    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "The file has no video."
        case .unreadable: return "The video could not be read."
        case .noSwing: return "No full swing was found. Keep your whole body in the frame and film one swing, start to finish."
        }
    }
}

/// Size and orientation of a video as it is shown (upright).
struct VideoInfo {
    var track: AVAssetTrack
    var uprightSize: CGSize
    var orientation: CGImagePropertyOrientation
    var fps: Double
    var duration: Double

    static func load(_ asset: AVURLAsset) async throws -> VideoInfo {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw AnalysisError.noVideoTrack }
        let (size, transform, fps) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration).seconds
        let o = orientation(transform)
        let rotated = o == .right || o == .left
        let upright = rotated ? CGSize(width: size.height, height: size.width) : size
        return VideoInfo(track: track, uprightSize: upright, orientation: o, fps: Double(fps), duration: duration)
    }

    /// The Vision orientation that turns the stored buffer upright.
    static func orientation(_ t: CGAffineTransform) -> CGImagePropertyOrientation {
        if t.a == 0 && t.b == 1 && t.c == -1 && t.d == 0 { return .right }
        if t.a == 0 && t.b == -1 && t.c == 1 && t.d == 0 { return .left }
        if t.a == -1 && t.d == -1 { return .down }
        return .up
    }
}

enum VideoAnalyzer {
    static let maxPoseFrames = 450.0

    private static let jointMap: [(Joint, VNHumanBodyPoseObservation.JointName)] = [
        (.nose, .nose), (.neck, .neck), (.leftEar, .leftEar), (.rightEar, .rightEar),
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.leftHip, .leftHip), (.rightHip, .rightHip), (.root, .root),
        (.leftKnee, .leftKnee), (.rightKnee, .rightKnee), (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]

    /// Body pose for the swing, with only frames that have hands, shoulders and hips.
    /// A short clip is analysed evenly (up to `maxPoseFrames`). A long clip (e.g. walking from the phone to the
    /// ball first) gets a sparse pass to find the swing, then a dense pass over just the swing window.
    /// - Parameter progress: 0...1, called from the analysing thread.
    static func poses(url: URL, slowMotionFactor: Double,
                      progress: @escaping @Sendable (Double) -> Void) async throws -> [PoseFrame] {
        let asset = AVURLAsset(url: url)
        let info = try await VideoInfo.load(asset)
        let factor = max(slowMotionFactor, 1)
        let total = max(info.fps * info.duration, 1)
        if total <= maxPoseFrames * 1.2 {
            return try read(asset, info, from: 0, to: info.duration, step: 1, factor: factor, progress: progress)
        }
        let coarseStep = max(1, Int((total / 300).rounded(.up)))
        let coarse = try read(asset, info, from: 0, to: info.duration, step: coarseStep, factor: factor) { progress($0 * 0.4) }
        guard let window = SwingPhaseDetector.swingWindow(coarse) else {
            let step = max(1, Int((total / maxPoseFrames).rounded(.up)))
            return try read(asset, info, from: 0, to: info.duration, step: step, factor: factor) { progress(0.4 + $0 * 0.6) }
        }
        let from = window.lowerBound * factor, to = min(info.duration, window.upperBound * factor)
        let frames = max((to - from) * info.fps, 1)
        let step = max(1, Int((frames / maxPoseFrames).rounded(.up)))
        return try read(asset, info, from: from, to: to, step: step, factor: factor) { progress(0.4 + $0 * 0.6) }
    }

    /// Runs body pose on every `step`-th frame between `from` and `to` (video seconds).
    private static func read(_ asset: AVURLAsset, _ info: VideoInfo, from: Double, to: Double, step: Int,
                             factor: Double, progress: (Double) -> Void) throws -> [PoseFrame] {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 6000),
                                       end: CMTime(seconds: to, preferredTimescale: 6000))
        let out = AVAssetReaderTrackOutput(track: info.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { throw AnalysisError.unreadable }
        reader.add(out)
        guard reader.startReading() else { throw reader.error ?? AnalysisError.unreadable }
        let expected = max((to - from) * info.fps, 1)
        var frames: [PoseFrame] = []
        var index = 0
        while let sample = out.copyNextSampleBuffer() {
            defer { index += 1 }
            if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
            guard index % step == 0, let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if let f = pose(pixels, orientation: info.orientation, size: info.uprightSize, time: t / factor) {
                frames.append(f)
            }
            progress(min(1, Double(index) / expected))
        }
        if reader.status == .failed { throw reader.error ?? AnalysisError.unreadable }
        return frames
    }

    static func pose(_ pixels: CVPixelBuffer, orientation: CGImagePropertyOrientation, size: CGSize,
                     time: Double) -> PoseFrame? {
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:])
        guard (try? handler.perform([request])) != nil, let people = request.results, !people.isEmpty else { return nil }
        // The golfer is the largest person in view.
        let golfer = people.max { area($0) < area($1) }
        guard let obs = golfer, let points = try? obs.recognizedPoints(.all) else { return nil }
        var joints: [Joint: Pt] = [:]
        for (j, name) in jointMap {
            guard let p = points[name], p.confidence > 0.2 else { continue }
            joints[j] = Pt(x: Double(p.location.x) * size.width, y: Double(1 - p.location.y) * size.height)
        }
        let f = PoseFrame(time: time, joints: joints)
        return f.isUsable ? f : nil
    }

    private static func area(_ o: VNHumanBodyPoseObservation) -> Double {
        guard let pts = try? o.recognizedPoints(.all).values.filter({ $0.confidence > 0.2 }), pts.count > 2 else { return 0 }
        let xs = pts.map { Double($0.location.x) }, ys = pts.map { Double($0.location.y) }
        return ((xs.max() ?? 0) - (xs.min() ?? 0)) * ((ys.max() ?? 0) - (ys.min() ?? 0))
    }

    // MARK: 3D

    /// Shoulder and hip turn from address to top and the lead-arm angle at the top, from Vision's 3D body pose.
    static func pose3D(url: URL, address: Double, top: Double, hand: Handedness) async -> Pose3DSummary? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        guard let a = await body3D(gen, at: address), let t = await body3D(gen, at: top) else { return nil }

        func yaw(_ o: VNHumanBodyPose3DObservation, _ l: VNHumanBodyPose3DObservation.JointName,
                 _ r: VNHumanBodyPose3DObservation.JointName) -> Double? {
            guard let pl = try? o.recognizedPoint(l).position, let pr = try? o.recognizedPoint(r).position else { return nil }
            let dx = Double(pl.columns.3.x - pr.columns.3.x), dz = Double(pl.columns.3.z - pr.columns.3.z)
            return atan2(dz, dx) * 180 / .pi
        }
        func turn(_ l: VNHumanBodyPose3DObservation.JointName, _ r: VNHumanBodyPose3DObservation.JointName) -> Double? {
            guard let y0 = yaw(a, l, r), let y1 = yaw(t, l, r) else { return nil }
            var d = (y1 - y0).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 }
            if d < -180 { d += 360 }
            return abs(d)
        }
        var elbow: Double?
        let names: (VNHumanBodyPose3DObservation.JointName, VNHumanBodyPose3DObservation.JointName,
                    VNHumanBodyPose3DObservation.JointName) = hand == .right
            ? (.leftShoulder, .leftElbow, .leftWrist) : (.rightShoulder, .rightElbow, .rightWrist)
        if let s = try? t.recognizedPoint(names.0).position.columns.3,
           let e = try? t.recognizedPoint(names.1).position.columns.3,
           let w = try? t.recognizedPoint(names.2).position.columns.3 {
            let u = SIMD3<Double>(Double(s.x - e.x), Double(s.y - e.y), Double(s.z - e.z))
            let v = SIMD3<Double>(Double(w.x - e.x), Double(w.y - e.y), Double(w.z - e.z))
            let d = (u * u).sum().squareRoot() * (v * v).sum().squareRoot()
            if d > 0 { elbow = acos(max(-1, min(1, (u * v).sum() / d))) * 180 / .pi }
        }
        return Pose3DSummary(shoulderTurn: turn(.leftShoulder, .rightShoulder), hipTurn: turn(.leftHip, .rightHip),
                             leadElbowAtTop: elbow)
    }

    private static func body3D(_ gen: AVAssetImageGenerator, at seconds: Double) async -> VNHumanBodyPose3DObservation? {
        guard let image = try? await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 6000)).image else { return nil }
        let request = VNDetectHumanBodyPose3DRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first
    }
}

import AVFoundation
import CoreGraphics
import Vision

/// Finds the ball's flight with Vision's trajectory detection, and measures the ball's size at address.
enum BallTracker {
    /// Ball paths seen by Vision between `fromReal` and `toReal` (real seconds), in upright pixels.
    /// - Parameter ball: ball position at address; the search area is everything above the ball.
    static func candidatePaths(url: URL, slowMotionFactor: Double, fromReal: Double, toReal: Double, ball: Pt?,
                               progress: @escaping @Sendable (Double) -> Void) async throws -> [[TrackPoint]] {
        let asset = AVURLAsset(url: url)
        let info = try await VideoInfo.load(asset)
        let factor = max(slowMotionFactor, 1)
        let start = max(0, fromReal * factor), end = min(info.duration, toReal * factor)
        guard end > start else { return [] }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 6000),
                                       end: CMTime(seconds: end, preferredTimescale: 6000))
        let out = AVAssetReaderTrackOutput(track: info.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { throw AnalysisError.unreadable }
        reader.add(out)
        guard reader.startReading() else { throw reader.error ?? AnalysisError.unreadable }

        let w = info.uprightSize.width, h = info.uprightSize.height
        let request = VNDetectTrajectoriesRequest(frameAnalysisSpacing: .zero, trajectoryLength: 6)
        request.objectMinimumNormalizedRadius = 0.001
        request.objectMaximumNormalizedRadius = 0.06
        if let ball {
            // Vision's region is normalized with the origin at the bottom left. Keep from just below the ball up.
            let bottom = max(0, 1 - ball.y / h - 0.06)
            request.regionOfInterest = CGRect(x: 0, y: bottom, width: 1, height: 1 - bottom)
        }

        var paths: [UUID: [TrackPoint]] = [:]
        while let sample = out.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
            let now = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let handler = VNImageRequestHandler(cmSampleBuffer: sample, orientation: info.orientation, options: [:])
            try? handler.perform([request])
            for obs in request.results ?? [] {
                func point(_ p: VNPoint, _ t: Double) -> TrackPoint {
                    TrackPoint(time: t / factor, x: p.location.x * w, y: (1 - p.location.y) * h)
                }
                if var existing = paths[obs.uuid] {
                    if let last = obs.detectedPoints.last, (existing.last?.time ?? -1) < now / factor {
                        existing.append(point(last, now))
                        paths[obs.uuid] = existing
                    }
                } else {
                    // First sighting: spread its points over the observation's time range.
                    let pts = obs.detectedPoints
                    let t0 = obs.timeRange.start.seconds, t1 = obs.timeRange.end.seconds
                    let n = max(pts.count - 1, 1)
                    let span = t1.isFinite && t0.isFinite && t1 > t0 ? (t1 - t0) : 0
                    paths[obs.uuid] = pts.enumerated().map { i, p in point(p, t0 + span * Double(i) / Double(n)) }
                }
            }
            progress(min(1, (now - start) / max(end - start, 1e-3)))
        }
        return Array(paths.values)
    }

    /// The ball's diameter in pixels at `realTime`, found as the bright blob under `ball`.
    static func ballDiameter(url: URL, slowMotionFactor: Double, realTime: Double, ball: Pt) async -> Double? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let t = CMTime(seconds: realTime * max(slowMotionFactor, 1), preferredTimescale: 6000)
        guard let image = try? await gen.image(at: t).image else { return nil }
        return diameter(in: image, at: ball)
    }

    /// Flood-fills the brightest spot within 12 px of `ball` down to halfway between its brightness and the
    /// surrounding average, and returns the blob's equivalent diameter in pixels.
    static func diameter(in image: CGImage, at ball: Pt) -> Double? {
        let size = 120
        let originX = Int(ball.x) - size / 2, originY = Int(ball.y) - size / 2
        guard let crop = image.cropping(to: CGRect(x: originX, y: originY, width: size, height: size)) else { return nil }
        let cw = crop.width, ch = crop.height
        var gray = [UInt8](repeating: 0, count: cw * ch)
        let drawn: Bool = gray.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: cw, height: ch, bitsPerComponent: 8,
                                      bytesPerRow: cw, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: cw, height: ch))
            return true
        }
        guard drawn else { return nil }
        // Centre of the tap inside the crop (the crop may be clipped at the image edge).
        let cx = min(cw - 1, max(0, Int(ball.x) - max(0, originX)))
        let cy = min(ch - 1, max(0, Int(ball.y) - max(0, originY)))
        var best = (i: cy * cw + cx, v: UInt8(0))
        for y in max(0, cy - 12)...min(ch - 1, cy + 12) {
            for x in max(0, cx - 12)...min(cw - 1, cx + 12) where gray[y * cw + x] > best.v {
                best = (y * cw + x, gray[y * cw + x])
            }
        }
        let mean = gray.reduce(0) { $0 + Int($1) } / max(gray.count, 1)
        let threshold = (Int(best.v) + mean) / 2
        guard Int(best.v) - mean > 25 else { return nil }
        var seen = [Bool](repeating: false, count: gray.count)
        var stack = [best.i]
        var area = 0
        while let i = stack.popLast() {
            guard !seen[i], Int(gray[i]) >= threshold else { continue }
            seen[i] = true
            area += 1
            if area > 4000 { return nil }
            let x = i % cw, y = i / cw
            if x > 0 { stack.append(i - 1) }
            if x < cw - 1 { stack.append(i + 1) }
            if y > 0 { stack.append(i - cw) }
            if y < ch - 1 { stack.append(i + cw) }
        }
        let d = 2 * (Double(area) / .pi).squareRoot()
        return (3...80).contains(d) ? d : nil
    }
}

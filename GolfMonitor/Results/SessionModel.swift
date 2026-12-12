import AVFoundation
import Observation
import SwiftUI

enum TapMode {
    case none, ball, target, manualTrace
}

/// One open session: playback, analysis jobs and taps on the video.
@MainActor @Observable
final class SessionModel {
    var record: SessionRecord
    let player: AVPlayer
    let videoURL: URL?
    var videoSize: CGSize = .zero
    var duration: Double = 0
    /// Video seconds.
    var currentTime: Double = 0
    var isPlaying = false
    var busy: String?
    var progress: Double = 0
    var errorText: String?
    var tapMode: TapMode = .none
    var manualPoints: [TrackPoint] = []
    var ballView: CameraView = .downTheLine
    private var timeToken: Any?
    private var job: Task<Void, Never>?

    init(record: SessionRecord) {
        self.record = record
        let url = try? SessionStore.videoURL(record)
        videoURL = url
        player = AVPlayer(url: url ?? URL(fileURLWithPath: "/dev/null"))
        player.actionAtItemEnd = .pause
        ballView = record.ballReport?.view ?? record.report?.view ?? record.viewOverride ?? .downTheLine
    }

    var factor: Double { max(record.slowMotionFactor, 1) }
    var realTime: Double { currentTime / factor }

    func start() {
        timeToken = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = t.seconds
                self.isPlaying = self.player.rate != 0
            }
        }
        guard let url = videoURL else { return }
        Task {
            if let info = try? await VideoInfo.load(AVURLAsset(url: url)) {
                videoSize = info.uprightSize
                duration = info.duration
            }
        }
    }

    func stop() {
        if let timeToken { player.removeTimeObserver(timeToken) }
        timeToken = nil
        player.pause()
        job?.cancel()
    }

    // MARK: Playback

    func togglePlay(slow: Bool) {
        if player.rate != 0 { player.pause(); return }
        if duration > 0, currentTime >= duration - 0.05 { player.seek(to: .zero) }
        player.playImmediately(atRate: slow ? 0.25 : 1)
    }

    func seek(video seconds: Double) {
        player.pause()
        let t = CMTime(seconds: max(0, min(seconds, duration)), preferredTimescale: 6000)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = t.seconds
    }

    func seek(real seconds: Double) { seek(video: seconds * factor) }

    func step(_ frames: Int) {
        player.pause()
        player.currentItem?.step(byCount: frames)
    }

    func jump(to phaseIndex: Int) {
        guard let f = record.frames, f.indices.contains(phaseIndex) else { return }
        seek(real: f[phaseIndex].time)
    }

    /// Show the corrected (target) posture in the second colour. Remembered between sessions.
    var showTargetPose = UserDefaults.standard.object(forKey: "showTargetPose") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showTargetPose, forKey: "showTargetPose") }
    }
    /// Show the target swing path and plane line in the second colour. Remembered between sessions.
    var showTargetPath = UserDefaults.standard.object(forKey: "showTargetPath") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showTargetPath, forKey: "showTargetPath") }
    }

    /// The analysed frame nearest the current time.
    var currentPose: PoseFrame? { currentPoseIndex.flatMap { record.frames?[$0] } }

    /// The corrected ("target") pose for the current frame.
    var targetPose: PoseFrame? {
        guard showTargetPose, let i = currentPoseIndex, let f = record.frames, let r = record.report else { return nil }
        return IdealPose.target(for: i, frames: f, report: r)
    }

    var currentPoseIndex: Int? {
        guard let f = record.frames, !f.isEmpty else { return nil }
        let t = realTime
        var lo = 0, hi = f.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if f[mid].time < t { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(f[lo - 1].time - t) < abs(f[lo].time - t) { lo -= 1 }
        return abs(f[lo].time - t) < 0.1 ? lo : nil
    }

    // MARK: Swing analysis

    func analyzeSwing() {
        guard let url = videoURL, busy == nil else { return }
        busy = "Finding your body in each frame…"
        progress = 0
        errorText = nil
        let factor = factor
        let forced = record.viewOverride
        let roll = record.cameraRoll
        job = Task {
            let result: Result<(frames: [PoseFrame], report: SwingReport, p3: Pose3DSummary?), Error> = await Task.detached {
                do {
                    let frames = try await VideoAnalyzer.poses(url: url, slowMotionFactor: factor) { p in
                        Task { @MainActor [weak self] in self?.progress = p }
                    }
                    let size = try await VideoInfo.load(AVURLAsset(url: url)).uprightSize
                    let imgSize = Pt(x: Double(size.width), y: Double(size.height))
                    guard let first = SwingAnalyzer.analyze(frames, view: forced, cameraRoll: roll, imageSize: imgSize)
                    else { throw AnalysisError.noSwing }
                    let p = first.phases
                    let p3 = await VideoAnalyzer.pose3D(url: url, address: frames[p.address].time * factor,
                                                        top: frames[p.top].time * factor, hand: first.handedness)
                    let report = SwingAnalyzer.analyze(frames, pose3D: p3, view: forced, cameraRoll: roll,
                                                       imageSize: imgSize) ?? first
                    return .success((frames: frames, report: report, p3: p3))
                } catch {
                    return .failure(error)
                }
            }.value
            busy = nil
            switch result {
            case .success(let r):
                record.frames = r.frames
                record.report = r.report
                record.pose3D = r.p3
                if record.ballReport == nil { ballView = r.report.view }
                save()
                jump(to: r.report.phases.impact)
            case .failure(let e):
                if !(e is CancellationError) { errorText = e.localizedDescription }
            }
        }
    }

    func setView(_ v: CameraView) {
        record.viewOverride = v
        guard let frames = record.frames else { save(); return }
        let size = Pt(x: Double(videoSize.width), y: Double(videoSize.height))
        if let r = SwingAnalyzer.analyze(frames, pose3D: record.pose3D, view: v, cameraRoll: record.cameraRoll,
                                         imageSize: size) { record.report = r }
        save()
    }

    // MARK: Ball

    func beginBallTap() {
        tapMode = .ball
        if let r = record.report, let f = record.frames { seek(real: f[r.phases.address].time) }
    }

    func handleTap(_ p: Pt) {
        switch tapMode {
        case .none: return
        case .ball:
            record.ball = p
            record.ballDiameterPx = nil
            tapMode = .none
            save()
            measureBall()
        case .target:
            record.target = p
            tapMode = .none
            recomputeBall()
        case .manualTrace:
            manualPoints.removeAll { abs($0.time - realTime) < 1e-4 }
            manualPoints.append(TrackPoint(time: realTime, x: p.x, y: p.y))
            manualPoints.sort { $0.time < $1.time }
            step(1)
        }
    }

    private func measureBall() {
        guard let url = videoURL, let ball = record.ball else { return }
        let t = realTime, factor = factor
        Task {
            let d = await BallTracker.ballDiameter(url: url, slowMotionFactor: factor, realTime: t, ball: ball)
            record.ballDiameterPx = d
            save()
        }
    }

    var impactReal: Double? {
        guard let r = record.report, let f = record.frames else { return nil }
        return f[r.phases.impact].time
    }

    func traceBall() {
        guard let url = videoURL, let ball = record.ball, busy == nil else { return }
        busy = "Looking for the ball's flight…"
        progress = 0
        errorText = nil
        let factor = factor
        let from = (impactReal ?? 0) - 0.05
        let to = (impactReal ?? (duration / factor)) + 3
        let maxStart = max(60, (record.ballDiameterPx ?? 10) * 12)
        job = Task {
            let result: Result<[[TrackPoint]], Error> = await Task.detached {
                do {
                    return .success(try await BallTracker.candidatePaths(
                        url: url, slowMotionFactor: factor, fromReal: from, toReal: to, ball: ball) { p in
                            Task { @MainActor [weak self] in self?.progress = p }
                        })
                } catch {
                    return .failure(error)
                }
            }.value
            busy = nil
            switch result {
            case .success(let paths):
                if let path = BallFlightMath.pickTrajectory(paths, ball: ball, notBefore: max(0, from),
                                                            maxStartDistance: maxStart) {
                    record.ballPath = path
                    record.ballPathIsManual = false
                    recomputeBall()
                } else {
                    errorText = "The ball's flight wasn't found. Use Trace by hand: step through the frames after impact and tap the ball in each."
                }
            case .failure(let e):
                if !(e is CancellationError) { errorText = e.localizedDescription }
            }
        }
    }

    func beginManualTrace() {
        manualPoints = []
        tapMode = .manualTrace
        if let t = impactReal { seek(real: t) }
    }

    func finishManualTrace() {
        tapMode = .none
        guard manualPoints.count >= 3 else {
            errorText = "Tap the ball in at least 3 frames."
            return
        }
        record.ballPath = manualPoints
        record.ballPathIsManual = true
        recomputeBall()
    }

    func recomputeBall() {
        guard let ball = record.ball, let path = record.ballPath else { save(); return }
        let hand = record.report?.handedness ?? .right
        record.ballReport = BallFlightMath.analyze(points: path, ball: ball, view: ballView, hand: hand,
                                                   target: record.target, ballDiameterPx: record.ballDiameterPx)
        if record.ballReport == nil { errorText = "The traced path is too short to measure." }
        save()
    }

    func clearBall() {
        record.ballPath = nil
        record.ballReport = nil
        record.target = nil
        save()
    }

    func save() {
        do { try SessionStore.save(record) } catch { errorText = error.localizedDescription }
    }
}

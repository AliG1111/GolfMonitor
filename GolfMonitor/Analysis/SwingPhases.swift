import Foundation

/// Indices into the analysed frames for the key positions of one swing.
struct SwingPhases: Codable, Equatable {
    var address: Int
    var top: Int
    var impact: Int
    var finish: Int

    /// Backswing time in real seconds.
    func backswing(_ f: [PoseFrame]) -> Double { f[top].time - f[address].time }
    /// Downswing time in real seconds.
    func downswing(_ f: [PoseFrame]) -> Double { f[impact].time - f[top].time }
}

/// Finds address, top, impact and finish from the hand path.
///
/// The fastest hand movement in the clip is taken as the downswing. The top is the highest hand position in the
/// 2 s before it, impact the lowest hand position after the top, address the last moment before the top when the
/// hands were still near their lowest point (the takeaway), and the finish the first moment the hands are still
/// again at least 0.3 s after impact.
enum SwingPhaseDetector {
    /// Real-time window around the fastest hand movement (the downswing) in sparsely sampled frames:
    /// 2.5 s before it to 2 s after it. Used to analyse only the swing in a long clip.
    static func swingWindow(_ frames: [PoseFrame]) -> ClosedRange<Double>? {
        guard frames.count >= 4 else { return nil }
        let torsos = frames.compactMap { f -> Double? in
            guard let s = f.shoulders, let h = f.hips else { return nil }
            return s.distance(to: h)
        }
        guard let torso = Numeric.median(torsos), torso > 1 else { return nil }
        var best: (time: Double, speed: Double)?
        for i in 1..<frames.count {
            guard let a = frames[i - 1].hands, let b = frames[i].hands else { continue }
            let dt = frames[i].time - frames[i - 1].time
            guard dt > 0 else { continue }
            let v = a.distance(to: b) / torso / dt
            if best == nil || v > (best?.speed ?? 0) { best = ((frames[i].time + frames[i - 1].time) / 2, v) }
        }
        guard let peak = best, peak.speed > 1 else { return nil }
        return max(0, peak.time - 2.5)...(peak.time + 2.0)
    }

    static func detect(_ frames: [PoseFrame]) -> SwingPhases? {
        let n = frames.count
        guard n >= 8, frames.allSatisfy(\.isUsable) else { return nil }
        let hx = Numeric.smooth(frames.map { $0.hands?.x ?? 0 }, 1)
        let hy = Numeric.smooth(frames.map { $0.hands?.y ?? 0 }, 1)
        let hands = zip(hx, hy).map { Pt(x: $0, y: $1) }
        let torsos = frames.compactMap { f -> Double? in
            guard let s = f.shoulders, let h = f.hips else { return nil }
            return s.distance(to: h)
        }
        guard let torso = Numeric.median(torsos), torso > 1 else { return nil }

        // Hand speed in torso lengths per second.
        var speed = [Double](repeating: 0, count: n)
        for i in 1..<n {
            let dt = max(frames[i].time - frames[i - 1].time, 1e-4)
            speed[i] = hands[i].distance(to: hands[i - 1]) / torso / dt
        }
        speed = Numeric.smooth(speed, 1)
        guard let peak = speed.indices.max(by: { speed[$0] < speed[$1] }), peak > 1 else { return nil }

        let peakTime = frames[peak].time
        let topCandidates = (0...peak).filter { frames[$0].time >= peakTime - 2.0 }
        guard let top = topCandidates.min(by: { hy[$0] < hy[$1] }) else { return nil }

        let impactCandidates = (top..<n).filter { frames[$0].time <= peakTime + 0.25 }
        guard let impact = impactCandidates.max(by: { hy[$0] < hy[$1] }), impact > top else { return nil }

        // The hands are lowest at address; the takeaway is the last moment they were still near that spot.
        let before = topCandidates.filter { $0 < top }
        guard let lowest = before.max(by: { hy[$0] < hy[$1] }) else { return nil }
        var address = lowest
        for i in stride(from: top, through: lowest, by: -1) where hands[i].distance(to: hands[lowest]) < 0.12 * torso {
            address = i
            break
        }
        if address >= top { address = max(0, top - 1) }

        var finish = n - 1
        let impactTime = frames[impact].time
        for i in (impact + 1)..<n where frames[i].time >= impactTime + 0.3 {
            if speed[i] < 0.6 || frames[i].time > impactTime + 3 {
                finish = i
                break
            }
        }
        guard address < top, top < impact, impact < finish else { return nil }
        return SwingPhases(address: address, top: top, impact: impact, finish: finish)
    }
}

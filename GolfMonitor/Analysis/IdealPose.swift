import Foundation

/// A "target" version of the golfer's pose for the review overlay: the same body, with the measured faults
/// corrected. It is a coaching guide, not a model of a perfect swing.
///
/// Down the line: the hips stay back where they were at address (no early extension) and the spine keeps its
/// address bend until impact (no standing up).
/// Face-on: the hips don't slide away from the target on the backswing, the head stays within 10% of a shoulder
/// width of its address spot, the hips shift toward the target in the downswing (to 20% of a shoulder width at
/// impact), and the spine tilts at least 15° away from the target around impact.
enum IdealPose {
    private static let upper: Set<Joint> = [.nose, .neck, .leftEar, .rightEar, .leftShoulder, .rightShoulder,
                                            .leftElbow, .rightElbow, .leftWrist, .rightWrist]
    private static let hipsAndUp: Set<Joint> = upper.union([.leftHip, .rightHip, .root])

    static func target(for index: Int, frames f: [PoseFrame], report r: SwingReport) -> PoseFrame? {
        guard f.indices.contains(index) else { return nil }
        let p = r.phases
        let a = f[p.address]
        var pose = f[index]
        guard let ah = a.hips, pose.hips != nil else { return nil }
        let side: Double = r.handedness == .right ? 1 : -1   // + = toward the ball (DTL) / target (face-on)

        switch r.view {
        case .downTheLine:
            if let h = pose.hips {
                let toward = (h.x - ah.x) * side
                if toward > 0 { pose = shift(pose, by: -toward * side, joints: hipsAndUp, kneesHalf: true) }
            }
            if index <= p.impact, let target = signedBend(a, side), let now = signedBend(pose, side) {
                pose = rotateUpper(pose, by: (target - now) * side)
            }
        case .faceOn:
            let sw = max(abs((a[.leftShoulder]?.x ?? 0) - (a[.rightShoulder]?.x ?? 0)), 1)
            let t = pose.time
            let topT = f[p.top].time, impT = f[p.impact].time
            // Hip position toward the target that the pose should have at least.
            var minShift = -0.05 * sw
            if t > topT { minShift = min(1, (t - topT) / max(impT - topT, 1e-3)) * 0.2 * sw }
            if let h = pose.hips {
                let shiftNow = (h.x - ah.x) * side
                if shiftNow < minShift { pose = shift(pose, by: (minShift - shiftNow) * side, joints: hipsAndUp, kneesHalf: true) }
            }
            if let n0 = a[.nose], let n = pose[.nose] {
                let d = (n.x - n0.x) * side
                let lo = -0.1 * sw, hi = t > topT ? 0.0 : 0.1 * sw
                let fix = d < lo ? lo - d : (d > hi ? hi - d : 0)
                if fix != 0 { pose = shift(pose, by: fix * side, joints: upper, kneesHalf: false) }
            }
            if t >= topT + 0.6 * (impT - topT), t <= impT + 0.1, let tilt = signedTilt(pose, side), tilt < 15 {
                pose = rotateUpper(pose, by: -(15 - tilt) * side)
            }
        }
        return pose
    }

    /// Forward bend toward the ball, degrees from vertical (down the line).
    static func signedBend(_ f: PoseFrame, _ side: Double) -> Double? {
        guard let s = f.shoulders, let h = f.hips else { return nil }
        return atan2((s.x - h.x) * side, h.y - s.y) * 180 / .pi
    }

    /// Tilt away from the target, degrees from vertical (face-on).
    static func signedTilt(_ f: PoseFrame, _ side: Double) -> Double? {
        guard let s = f.shoulders, let h = f.hips else { return nil }
        return atan2(-(s.x - h.x) * side, h.y - s.y) * 180 / .pi
    }

    /// Moves `joints` sideways by `dx` pixels; knees move half as far so the legs stay connected.
    static func shift(_ f: PoseFrame, by dx: Double, joints: Set<Joint>, kneesHalf: Bool) -> PoseFrame {
        var out = f
        for (key, p) in f.joints {
            guard let j = Joint(rawValue: key) else { continue }
            if joints.contains(j) {
                out.joints[key] = Pt(x: p.x + dx, y: p.y)
            } else if kneesHalf, j == .leftKnee || j == .rightKnee {
                out.joints[key] = Pt(x: p.x + dx / 2, y: p.y)
            }
        }
        return out
    }

    /// Rotates the upper body about the hip centre by `degrees` (+ = clockwise on screen, leaning right).
    static func rotateUpper(_ f: PoseFrame, by degrees: Double) -> PoseFrame {
        guard let c = f.hips, abs(degrees) > 0.1 else { return f }
        let a = degrees * .pi / 180, cs = cos(a), sn = sin(a)
        var out = f
        for (key, p) in f.joints {
            guard let j = Joint(rawValue: key), upper.contains(j) else { continue }
            let d = p - c
            out.joints[key] = Pt(x: c.x + d.x * cs - d.y * sn, y: c.y + d.x * sn + d.y * cs)
        }
        return out
    }
}

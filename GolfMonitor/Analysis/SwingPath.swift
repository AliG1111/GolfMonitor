import Foundation

/// Swing path from the hands, filmed down the line.
///
/// A camera can't see the clubface, and Vision doesn't track the club, so the path is judged from the hands:
/// at hip height, compare where the hands pass on the way down with where they passed on the way back.
/// Coming down farther from the body (toward the ball) than on the way back is "over the top" (out-to-in);
/// coming down closer to the body is in-to-out.
enum SwingPath {
    /// Downswing hand position minus backswing hand position at hip height, toward the ball, in % of torso length.
    /// + = out-to-in, − = in-to-out. nil when the hands never cross hip height on both sides.
    static func handPathOffset(_ f: [PoseFrame], _ p: SwingPhases, _ hand: Handedness) -> Double? {
        let facing: Double = hand == .right ? 1 : -1
        let a = f[p.address]
        guard let hips = a.hips, let s = a.shoulders else { return nil }
        let torso = max(s.distance(to: hips), 1)
        let level = hips.y
        guard let back = crossing(f, from: p.address, to: p.top, at: level),
              let down = crossing(f, from: p.top, to: p.impact, at: level) else { return nil }
        return (down - back) * facing / torso * 100
    }

    /// x where the hand path crosses height `y` between frames `from` and `to` (linear interpolation).
    static func crossing(_ f: [PoseFrame], from: Int, to: Int, at y: Double) -> Double? {
        guard to > from else { return nil }
        for i in from..<to {
            guard let h0 = f[i].hands, let h1 = f[i + 1].hands else { continue }
            if (h0.y - y) * (h1.y - y) <= 0, h0.y != h1.y {
                let u = (y - h0.y) / (h1.y - h0.y)
                return h0.x + (h1.x - h0.x) * u
            }
        }
        return nil
    }

    static func label(_ offset: Double) -> String {
        if offset > 6 { return "out-to-in" }
        if offset < -6 { return "in-to-out" }
        return "neutral"
    }

    /// Target downswing hand path for the overlay: the backswing path moved slightly closer to the body
    /// (5% of torso length), from top to address.
    static func targetHandPath(_ f: [PoseFrame], _ p: SwingPhases, _ hand: Handedness, view: CameraView) -> [Pt] {
        let facing: Double = hand == .right ? 1 : -1
        guard let s = f[p.address].shoulders, let h = f[p.address].hips else { return [] }
        let shift = view == .downTheLine ? -0.05 * s.distance(to: h) * facing : 0
        return stride(from: p.top, through: p.address, by: -1).compactMap { f[$0].hands }
            .map { Pt(x: $0.x + shift, y: $0.y) }
    }
}

import Foundation

/// One ball position: real seconds and upright image pixels (y down).
struct TrackPoint: Codable, Equatable {
    var time: Double
    var x: Double
    var y: Double
    var pt: Pt { Pt(x: x, y: y) }
}

struct BallFlightReport: Codable, Equatable {
    var view: CameraView
    /// Down the line: start direction on screen, degrees, + = right of the target line.
    var startDirection: Double?
    /// Down the line: sideways curve as a percentage of the traced length, + = curving right.
    var curvePercent: Double?
    /// Shot shape name, e.g. "Push draw".
    var shape: String
    /// Face-on: launch angle above horizontal, degrees.
    var launchAngle: Double?
    /// Face-on: ball speed in metres per second (rough; scaled by the ball's size in the image).
    var ballSpeed: Double?
    var advice: String
}

enum BallFlightMath {
    static let ballDiameter = 0.04267   // metres

    /// Down the line: start direction and curve; face-on: launch angle and speed.
    /// - Parameters:
    ///   - ball: ball position at address.
    ///   - target: a point on the target line (down the line); nil = straight up the screen.
    ///   - ballDiameterPx: ball diameter at address in pixels (face-on speed scale).
    static func analyze(points: [TrackPoint], ball: Pt, view: CameraView, hand: Handedness,
                        target: Pt? = nil, ballDiameterPx: Double? = nil) -> BallFlightReport? {
        let pts = points.sorted { $0.time < $1.time }
        guard pts.count >= 3 else { return nil }
        switch view {
        case .downTheLine: return downTheLine(pts, ball: ball, hand: hand, target: target)
        case .faceOn: return faceOn(pts, ball: ball, hand: hand, ballDiameterPx: ballDiameterPx)
        }
    }

    /// Signed angle in degrees from vector a to vector b, + = clockwise on screen (y down), i.e. to the right
    /// for an upward vector.
    static func signedAngle(from a: Pt, to b: Pt) -> Double {
        atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y) * 180 / .pi
    }

    static func downTheLine(_ p: [TrackPoint], ball: Pt, hand: Handedness, target: Pt?) -> BallFlightReport? {
        let targetDir = (target ?? Pt(x: ball.x, y: ball.y - 1000)) - ball
        let k = min(5, max(2, p.count / 4))
        let early = p[k - 1].pt - ball
        guard early.length > 1, targetDir.length > 1 else { return nil }
        let start = signedAngle(from: targetDir, to: early)

        // Sideways distance of the last point from the start line, + = right of it.
        guard let last = p.last?.pt else { return nil }
        let u = early * (1 / early.length)
        let v = last - ball
        let along = v.x * u.x + v.y * u.y
        let side = u.x * v.y - u.y * v.x          // + = clockwise of the start line = right on screen
        guard along > 1 else { return nil }
        let curve = side / along * 100

        let startSide = start > 2 ? 1 : (start < -2 ? -1 : 0)
        let curveSide = curve > 4 ? 1 : (curve < -4 ? -1 : 0)
        let big = abs(curve) > 12
        let name = shapeName(startSide: startSide, curveSide: curveSide, big: big, hand: hand)
        return BallFlightReport(view: .downTheLine, startDirection: start, curvePercent: curve, shape: name,
                                launchAngle: nil, ballSpeed: nil,
                                advice: advice(startSide: startSide, curveSide: curveSide, hand: hand))
    }

    /// Names for the nine ball flights. Sides are on screen from behind: −1 left, 0 straight, +1 right.
    static func shapeName(startSide: Int, curveSide: Int, big: Bool, hand: Handedness) -> String {
        // Mirror a left-hander so "right" always means "away from the body side that pushes".
        let s = hand == .right ? startSide : -startSide
        let c = hand == .right ? curveSide : -curveSide
        let start = s > 0 ? "Push" : (s < 0 ? "Pull" : "")
        let shape: String
        switch c {
        case 1: shape = big ? "slice" : "fade"
        case -1: shape = big ? "hook" : "draw"
        default: shape = ""
        }
        if start.isEmpty && shape.isEmpty { return "Straight" }
        if start.isEmpty { return shape.prefix(1).uppercased() + shape.dropFirst() }
        if shape.isEmpty { return start }
        return "\(start) \(shape)"
    }

    static func advice(startSide: Int, curveSide: Int, hand: Handedness) -> String {
        let s = hand == .right ? startSide : -startSide
        let c = hand == .right ? curveSide : -curveSide
        var parts: [String] = []
        switch s {
        case 1: parts.append("The ball starts right of target, mostly because the clubface points right at impact. Check your grip and aim.")
        case -1: parts.append("The ball starts left of target, mostly because the clubface points left at impact. Check your aim and ball position.")
        default: parts.append("Good start line: your clubface was close to square to the target.")
        }
        if hand == .left, s != 0 {
            parts[0] = s > 0 ? "The ball starts away from your body side of the target (a push): the clubface is open at impact."
                             : "The ball starts toward your body side of the target (a pull): the clubface is closed at impact."
        }
        switch c {
        case 1: parts.append("It curves away (fade or slice): the face is open to your swing path. Strengthen your grip a little and swing more from the inside.")
        case -1: parts.append("It curves back (draw or hook): the face is closed to your swing path. Weaken your grip a little or let your body keep turning through impact.")
        default: parts.append("Little curve: face and path matched.")
        }
        return parts.joined(separator: " ")
    }

    static func faceOn(_ p: [TrackPoint], ball: Pt, hand: Handedness, ballDiameterPx: Double?) -> BallFlightReport? {
        let k = min(6, p.count)
        let first = p[0], kth = p[k - 1]
        let d = kth.pt - first.pt
        let dt = kth.time - first.time
        guard d.length > 1, dt > 0 else { return nil }
        // The target is to image right for a right-hander filmed face-on.
        let forward = d.x * (hand == .right ? 1 : -1)
        let launch = atan2(-d.y, abs(forward)) * 180 / .pi
        var speed: Double?
        if let dpx = ballDiameterPx, dpx > 1 {
            speed = d.length * (ballDiameter / dpx) / dt
        }
        let wrongWay = forward < 0
        let advice: String
        if wrongWay {
            advice = "The ball seems to move away from the target side. Check that you were filmed face-on with the target to the side."
        } else if launch < 8 {
            advice = "Low launch. With a driver, tee it higher, move the ball forward and hit slightly up on it."
        } else if launch > 20 {
            advice = "High launch. Check that you aren't scooping: keep your hands ahead of the ball with irons, and don't flip at impact."
        } else {
            advice = "Launch is in a typical range (8–20°). Use the same setup."
        }
        return BallFlightReport(view: .faceOn, startDirection: nil, curvePercent: nil,
                                shape: String(format: "Launch %.0f°", launch),
                                launchAngle: launch, ballSpeed: speed, advice: advice)
    }

    // MARK: Picking the ball's trajectory

    /// Picks the candidate path that starts closest to the ball (within `maxStartDistance` px) after `notBefore`,
    /// preferring longer paths.
    static func pickTrajectory(_ candidates: [[TrackPoint]], ball: Pt, notBefore: Double,
                               maxStartDistance: Double) -> [TrackPoint]? {
        let scored = candidates.compactMap { c -> ([TrackPoint], Double)? in
            guard let f = c.min(by: { $0.time < $1.time }), c.count >= 3,
                  f.time >= notBefore - 0.02 else { return nil }
            let dist = f.pt.distance(to: ball)
            guard dist <= maxStartDistance else { return nil }
            return (c, dist - Double(c.count) * 2)
        }
        return scored.min(by: { $0.1 < $1.1 })?.0
    }
}

import Foundation

/// A 2D point in upright image pixels: origin at the top left, x to the right, y down.
struct Pt: Codable, Equatable {
    var x: Double
    var y: Double

    static func + (a: Pt, b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Pt, b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Pt, s: Double) -> Pt { Pt(x: a.x * s, y: a.y * s) }

    var length: Double { (x * x + y * y).squareRoot() }
    func distance(to p: Pt) -> Double { (self - p).length }
    static func mid(_ a: Pt, _ b: Pt) -> Pt { Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
}

/// Body joints used by the swing analysis (a subset of Vision's 2D body pose joints).
enum Joint: String, Codable, CaseIterable {
    case nose, neck, leftEar, rightEar
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, root, leftKnee, rightKnee, leftAnkle, rightAnkle
}

/// One analysed video frame: joint positions in upright image pixels.
struct PoseFrame: Codable, Equatable {
    /// Real seconds from the start of the video (slow motion already removed).
    var time: Double
    /// Joint positions keyed by `Joint.rawValue`.
    var joints: [String: Pt]

    init(time: Double, joints: [Joint: Pt]) {
        self.time = time
        self.joints = Dictionary(uniqueKeysWithValues: joints.map { ($0.key.rawValue, $0.value) })
    }

    subscript(_ j: Joint) -> Pt? { joints[j.rawValue] }

    var hands: Pt? {
        guard let l = self[.leftWrist], let r = self[.rightWrist] else { return nil }
        return Pt.mid(l, r)
    }
    var shoulders: Pt? {
        guard let l = self[.leftShoulder], let r = self[.rightShoulder] else { return nil }
        return Pt.mid(l, r)
    }
    var hips: Pt? {
        guard let l = self[.leftHip], let r = self[.rightHip] else { return nil }
        return Pt.mid(l, r)
    }
    /// Rotates every joint by `degrees` about `center` (image coordinates, y down; + turns a point that is
    /// straight below `center` toward image left). Used to undo a camera that was not level side to side.
    func rotated(by degrees: Double, around center: Pt) -> PoseFrame {
        let a = degrees * .pi / 180, c = cos(a), s = sin(a)
        var out = self
        out.joints = joints.mapValues { p in
            let d = p - center
            return Pt(x: center.x + d.x * c - d.y * s, y: center.y + d.x * s + d.y * c)
        }
        return out
    }

    /// The frame has the joints the phase detector needs.
    var isUsable: Bool { hands != nil && shoulders != nil && hips != nil }
}

enum CameraView: String, Codable, CaseIterable {
    case faceOn, downTheLine
    var title: String { self == .faceOn ? "Face-on" : "Down the line" }
}

enum Handedness: String, Codable {
    case right, left
    var title: String { self == .right ? "Right-handed" : "Left-handed" }
}

enum CameraLevel {
    /// Side tilt of a portrait phone from its gravity vector (device axes, x right, y up, z out of the screen),
    /// for the recorded (unmirrored) image: 0 when level, + when true "down" leans toward image right.
    /// Rotating poses by this angle makes true vertical vertical. The front camera's image is left-right
    /// reversed relative to the device x axis.
    static func roll(gravityX gx: Double, gravityY gy: Double, frontCamera: Bool = false) -> Double {
        atan2(frontCamera ? -gx : gx, -gy) * 180 / .pi
    }

    /// How far the camera points up from horizontal, degrees (+ = up). The front camera looks along +z,
    /// the back camera along −z.
    static func pitchUp(gravityZ gz: Double, frontCamera: Bool = false) -> Double {
        asin(max(-1, min(1, frontCamera ? -gz : gz))) * 180 / .pi
    }
}

enum Numeric {
    /// Centred moving average with the given half window.
    static func smooth(_ v: [Double], _ half: Int) -> [Double] {
        guard half > 0, v.count > 2 else { return v }
        return v.indices.map { i in
            let lo = max(0, i - half), hi = min(v.count - 1, i + half)
            return v[lo...hi].reduce(0, +) / Double(hi - lo + 1)
        }
    }

    static func median(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Angle in degrees at `b` formed by a-b-c (0...180).
    static func angle(_ a: Pt, _ b: Pt, _ c: Pt) -> Double {
        let u = a - b, w = c - b
        let d = u.length * w.length
        guard d > 0 else { return 180 }
        let cosv = max(-1, min(1, (u.x * w.x + u.y * w.y) / d))
        return acos(cosv) * 180 / .pi
    }
}

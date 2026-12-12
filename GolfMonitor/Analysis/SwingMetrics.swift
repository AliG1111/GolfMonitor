import Foundation

enum Rating: String, Codable {
    case good, watch, fix
}

/// A swing fault that has a tip and a drill in `SwingTips`. Order = coaching priority (most important first).
enum Fault: String, Codable, CaseIterable {
    case noWeightShift, earlyExtension, lossOfPosture, headSway, hipSway, hipSlide, headAheadAtImpact
    case overTheTop, tooInToOut
    case smallShoulderTurn, bentLeadArm, noTiltAtImpact, headRise, headDip, posture
    case rushedBackswing, slowBackswing, poorFinish
}

struct Metric: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    /// The measured value in `unit`.
    var value: Double
    var unit: String
    /// Short text for the target range, e.g. "2.5–3.5 : 1".
    var target: String
    var rating: Rating
    var fault: Fault?
}

/// 3D measurements from Vision's 3D body pose at address and top (degrees). Any can be missing.
struct Pose3DSummary: Codable, Equatable {
    var shoulderTurn: Double?
    var hipTurn: Double?
    var leadElbowAtTop: Double?
}

struct SwingReport: Codable, Equatable {
    var view: CameraView
    var handedness: Handedness
    var phases: SwingPhases
    var metrics: [Metric]

    /// Faults to work on, most important first: every `fix`, then every `watch`.
    var faults: [Fault] {
        let rated = metrics.compactMap { m -> (Fault, Rating)? in m.fault.map { ($0, m.rating) } }
        let fix = rated.filter { $0.1 == .fix }.map(\.0)
        let watch = rated.filter { $0.1 == .watch }.map(\.0)
        let order = Fault.allCases
        func sort(_ f: [Fault]) -> [Fault] {
            Array(Set(f)).sorted { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
        }
        let first = sort(fix)
        return first + sort(watch).filter { !first.contains($0) }
    }
}

enum SwingAnalyzer {
    /// Face-on if the shoulders look wide compared with the torso length at address.
    static func detectView(_ f: PoseFrame) -> CameraView {
        guard let l = f[.leftShoulder], let r = f[.rightShoulder], let s = f.shoulders, let h = f.hips else {
            return .faceOn
        }
        let ratio = abs(l.x - r.x) / max(s.distance(to: h), 1)
        return ratio > 0.45 ? .faceOn : .downTheLine
    }

    /// Face-on: the hands are on the trail side at the top (image left for a right-hander).
    /// Down the line: a right-hander faces image right, so the nose is right of the shoulders at address.
    static func detectHandedness(_ frames: [PoseFrame], _ p: SwingPhases, _ view: CameraView) -> Handedness {
        switch view {
        case .faceOn:
            guard let hands = frames[p.top].hands, let hips = frames[p.top].hips else { return .right }
            return hands.x < hips.x ? .right : .left
        case .downTheLine:
            let a = frames[p.address]
            guard let nose = a[.nose], let s = a.shoulders else { return .right }
            return nose.x >= s.x ? .right : .left
        }
    }

    /// - Parameters:
    ///   - cameraRoll: the camera's side tilt in degrees (`CameraLevel.roll`); poses are levelled before measuring.
    ///   - imageSize: video size in pixels, for the levelling centre.
    static func analyze(_ raw: [PoseFrame], pose3D: Pose3DSummary? = nil, view forcedView: CameraView? = nil,
                        cameraRoll: Double? = nil, imageSize: Pt? = nil) -> SwingReport? {
        var frames = raw
        if let roll = cameraRoll, abs(roll) > 0.5 {
            let c = imageSize.map { Pt(x: $0.x / 2, y: $0.y / 2) } ?? Pt(x: 0, y: 0)
            frames = raw.map { $0.rotated(by: roll, around: c) }
        }
        guard let p = SwingPhaseDetector.detect(frames) else { return nil }
        let view = forcedView ?? detectView(frames[p.address])
        let hand = detectHandedness(frames, p, view)
        var m: [Metric] = [tempo(frames, p)]
        switch view {
        case .faceOn: m += faceOn(frames, p, hand)
        case .downTheLine: m += downTheLine(frames, p, hand)
        }
        m += threeD(frames, p, hand, view, pose3D)
        return SwingReport(view: view, handedness: hand, phases: p, metrics: m)
    }

    static func rate(_ v: Double, good: ClosedRange<Double>, watch: ClosedRange<Double>) -> Rating {
        good.contains(v) ? .good : (watch.contains(v) ? .watch : .fix)
    }

    static func tempo(_ f: [PoseFrame], _ p: SwingPhases) -> Metric {
        let ratio = p.backswing(f) / max(p.downswing(f), 1e-3)
        let r = rate(ratio, good: 2.5...3.5, watch: 2.0...4.2)
        return Metric(id: "tempo", name: "Tempo (back : down)", value: ratio, unit: ": 1", target: "2.5–3.5 : 1",
                      rating: r, fault: r == .good ? nil : (ratio < 3 ? .rushedBackswing : .slowBackswing))
    }

    // MARK: Face-on

    static func faceOn(_ f: [PoseFrame], _ p: SwingPhases, _ hand: Handedness) -> [Metric] {
        let dir: Double = hand == .right ? 1 : -1          // + = toward the target on screen
        let a = f[p.address], t = f[p.top], i = f[p.impact], fin = f[p.finish]
        guard let ls = a[.leftShoulder], let rs = a[.rightShoulder], let ah = a.hips else { return [] }
        let sw = max(abs(ls.x - rs.x), 1)                   // shoulder width at address, px
        var out: [Metric] = []

        if let n0 = a[.nose], let nt = t[.nose], let ni = i[.nose] {
            let sway = (nt.x - n0.x) * dir / sw * 100
            let r = rate(abs(sway), good: 0...20, watch: 0...35)
            out.append(Metric(id: "headSway", name: "Head move at top", value: sway, unit: "% shoulder width",
                              target: "within ±20%", rating: r, fault: r == .good ? nil : .headSway))
            let ahead = (ni.x - n0.x) * dir / sw * 100
            let ri = rate(ahead, good: -40...10, watch: -60...20)
            out.append(Metric(id: "headImpact", name: "Head at impact", value: ahead, unit: "% shoulder width",
                              target: "level or behind (−40 to +10%)", rating: ri,
                              fault: ri == .good ? nil : (ahead > 0 ? .headAheadAtImpact : .headSway)))
        }
        if let th = t.hips {
            let sway = (th.x - ah.x) * dir / sw * 100
            let r = sway >= -15 ? Rating.good : (sway >= -25 ? .watch : .fix)
            out.append(Metric(id: "hipSway", name: "Hip sway at top", value: sway, unit: "% shoulder width",
                              target: "no more than 15% away", rating: r, fault: r == .good ? nil : .hipSway))
        }
        if let ih = i.hips {
            let shift = (ih.x - ah.x) * dir / sw * 100
            let r = rate(shift, good: 8...50, watch: 0...65)
            out.append(Metric(id: "weightShift", name: "Hip shift to target at impact", value: shift,
                              unit: "% shoulder width", target: "8–50%", rating: r,
                              fault: r == .good ? nil : (shift < 8 ? .noWeightShift : .hipSlide)))
        }
        if let s = i.shoulders, let h = i.hips {
            // Positive = shoulders behind the hips (away from the target), as at a good impact.
            let tilt = atan2(-(s.x - h.x) * dir, h.y - s.y) * 180 / .pi
            let r = rate(tilt, good: 8...38, watch: 3...45)
            out.append(Metric(id: "tiltImpact", name: "Spine tilt at impact", value: tilt, unit: "°",
                              target: "8–38° away from target", rating: r, fault: r == .good ? nil : .noTiltAtImpact))
        }
        let leadAnkle: Joint = hand == .right ? .leftAnkle : .rightAnkle
        if let la = fin[leadAnkle], let fh = fin.hips {
            let gap = (la.x - fh.x) * dir / sw * 100
            let r = rate(gap, good: -100...30, watch: -100...50)
            out.append(Metric(id: "finish", name: "Hips over lead foot at finish", value: gap,
                              unit: "% shoulder width behind", target: "within 30%", rating: r,
                              fault: r == .good ? nil : .poorFinish))
        }
        return out
    }

    // MARK: Down the line

    /// Forward bend of the hip-to-shoulder line from vertical, in degrees.
    static func bend(_ f: PoseFrame) -> Double? {
        guard let s = f.shoulders, let h = f.hips else { return nil }
        return atan2(abs(s.x - h.x), h.y - s.y) * 180 / .pi
    }

    static func downTheLine(_ f: [PoseFrame], _ p: SwingPhases, _ hand: Handedness) -> [Metric] {
        let facing: Double = hand == .right ? 1 : -1       // + = toward the ball on screen
        let a = f[p.address], i = f[p.impact]
        guard let s = a.shoulders, let ah = a.hips else { return [] }
        let torso = max(s.distance(to: ah), 1)
        var out: [Metric] = []
        if let b0 = bend(a) {
            // A camera on the ground looking up makes the torso look more bent, so the range is generous.
            let r = rate(b0, good: 25...50, watch: 18...58)
            out.append(Metric(id: "posture", name: "Spine bend at address", value: b0, unit: "°",
                              target: "25–50°", rating: r, fault: r == .good ? nil : .posture))
            if let bi = bend(i) {
                let lost = b0 - bi
                let rr = lost <= 6 ? Rating.good : (lost <= 10 ? .watch : .fix)
                out.append(Metric(id: "postureKept", name: "Spine bend lost by impact", value: lost, unit: "°",
                                  target: "6° or less", rating: rr, fault: rr == .good ? nil : .lossOfPosture))
            }
        }
        if let ih = i.hips {
            let toward = (ih.x - ah.x) * facing / torso * 100
            let r = toward <= 6 ? Rating.good : (toward <= 12 ? .watch : .fix)
            out.append(Metric(id: "earlyExt", name: "Hips toward ball at impact", value: toward,
                              unit: "% torso length", target: "6% or less", rating: r,
                              fault: r == .good ? nil : .earlyExtension))
        }
        if let n0 = a[.nose], let ni = i[.nose] {
            let rise = (n0.y - ni.y) / torso * 100        // + = head moved up
            let r = rate(rise, good: -6...6, watch: -10...10)
            out.append(Metric(id: "headHeight", name: "Head height change at impact", value: rise,
                              unit: "% torso length", target: "within ±6%", rating: r,
                              fault: r == .good ? nil : (rise > 0 ? .headRise : .headDip)))
        }
        if let offset = SwingPath.handPathOffset(f, p, hand) {
            let r: Rating
            let fault: Fault?
            switch offset {
            case -15...6: r = .good; fault = nil
            case 6...12: r = .watch; fault = .overTheTop
            case 12...: r = .fix; fault = .overTheTop
            default: r = .watch; fault = .tooInToOut
            }
            out.append(Metric(id: "path", name: "Swing path (hands): " + SwingPath.label(offset), value: offset,
                              unit: "% torso length", target: "neutral to slightly in-to-out (−15 to +6%)",
                              rating: r, fault: fault))
        }
        return out
    }

    // MARK: 3D and arm

    static func threeD(_ f: [PoseFrame], _ p: SwingPhases, _ hand: Handedness, _ view: CameraView,
                       _ p3: Pose3DSummary?) -> [Metric] {
        var out: [Metric] = []
        if let st = p3?.shoulderTurn {
            let r = st >= 80 ? Rating.good : (st >= 65 ? .watch : .fix)
            out.append(Metric(id: "shoulderTurn", name: "Shoulder turn", value: st, unit: "°", target: "80° or more",
                              rating: r, fault: r == .good ? nil : .smallShoulderTurn))
        }
        if let ht = p3?.hipTurn {
            let r = rate(ht, good: 30...60, watch: 20...70)
            out.append(Metric(id: "hipTurn", name: "Hip turn", value: ht, unit: "°", target: "30–60°",
                              rating: r, fault: nil))
            if let st = p3?.shoulderTurn {
                let x = st - ht
                out.append(Metric(id: "xFactor", name: "X-factor (shoulders − hips)", value: x, unit: "°",
                                  target: "35–55°", rating: rate(x, good: 35...55, watch: 25...65), fault: nil))
            }
        }
        var elbow = p3?.leadElbowAtTop
        if elbow == nil, view == .faceOn {
            let t = f[p.top]
            let (s, e, w): (Joint, Joint, Joint) = hand == .right
                ? (.leftShoulder, .leftElbow, .leftWrist) : (.rightShoulder, .rightElbow, .rightWrist)
            if let a = t[s], let b = t[e], let c = t[w] { elbow = Numeric.angle(a, b, c) }
        }
        if let el = elbow {
            let r = el >= 160 ? Rating.good : (el >= 140 ? .watch : .fix)
            out.append(Metric(id: "leadArm", name: "Lead arm at top", value: el, unit: "°", target: "160° or straighter",
                              rating: r, fault: r == .good ? nil : .bentLeadArm))
        }
        return out
    }
}

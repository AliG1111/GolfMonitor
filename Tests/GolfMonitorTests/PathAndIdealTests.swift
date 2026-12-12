import XCTest

final class SwingPathTests: XCTestCase {
    /// Down-the-line synthetic swing with the downswing hands bowed up to `dx` px toward the ball
    /// (smoothly, zero at the top and at impact).
    func dtl(downswingShift dx: Double) -> [PoseFrame] {
        syntheticSwing(downTheLine: true).map { f in
            guard f.time > 1.3, f.time < 1.55 else { return f }
            let u = (f.time - 1.3) / 0.25
            let bow = dx * sin(.pi * u * u)
            var g = f
            for j in [Joint.leftWrist, .rightWrist] { if let p = f[j] { g.joints[j.rawValue] = Pt(x: p.x + bow, y: p.y) } }
            return g
        }
    }

    func testNeutralPath() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(dtl(downswingShift: 0)))
        let m = try XCTUnwrap(r.metrics.first { $0.id == "path" })
        XCTAssertEqual(SwingPath.label(m.value), "neutral")
        XCTAssertEqual(m.rating, .good)
    }

    func testOverTheTop() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(dtl(downswingShift: 45)))
        let m = try XCTUnwrap(r.metrics.first { $0.id == "path" })
        XCTAssertEqual(SwingPath.label(m.value), "out-to-in")
        XCTAssertTrue(r.faults.contains(.overTheTop))
    }

    func testInToOut() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(dtl(downswingShift: -60)))
        let m = try XCTUnwrap(r.metrics.first { $0.id == "path" })
        XCTAssertEqual(SwingPath.label(m.value), "in-to-out")
    }

    func testPathTipsExist() {
        XCTAssertFalse(SwingTips.tip(for: .overTheTop).drill.isEmpty)
        XCTAssertFalse(SwingTips.tip(for: .tooInToOut).drill.isEmpty)
    }
}

final class IdealPoseTests: XCTestCase {
    func testFaceOnTargetShiftsHipsAtImpact() throws {
        let f = syntheticSwing(hipShiftAtImpact: -10)
        let r = try XCTUnwrap(SwingAnalyzer.analyze(f))
        let ideal = try XCTUnwrap(IdealPose.target(for: r.phases.impact, frames: f, report: r))
        let sw = 160.0
        let shift = ((ideal.hips?.x ?? 0) - (f[r.phases.address].hips?.x ?? 0)) / sw
        XCTAssertEqual(shift, 0.2, accuracy: 0.02)
        // Feet don't move.
        XCTAssertEqual(ideal[.leftAnkle], f[r.phases.impact][.leftAnkle])
    }

    func testFaceOnTargetTiltsSpineAtImpact() throws {
        let f = syntheticSwing(hipShiftAtImpact: 30)
        let r = try XCTUnwrap(SwingAnalyzer.analyze(f))
        let ideal = try XCTUnwrap(IdealPose.target(for: r.phases.impact, frames: f, report: r))
        XCTAssertEqual(IdealPose.signedTilt(ideal, 1) ?? 0, 15, accuracy: 0.5)
    }

    func testDownTheLineKeepsHipsBackAndBend() throws {
        // Hips move 30 px toward the ball by impact and the torso stands up.
        let f = syntheticSwing(downTheLine: true).map { fr -> PoseFrame in
            guard fr.time >= 1.3 else { return fr }
            var g = fr
            for j in [Joint.leftHip, .rightHip] { if let p = fr[j] { g.joints[j.rawValue] = Pt(x: p.x + 30, y: p.y) } }
            for j in [Joint.leftShoulder, .rightShoulder] { if let p = fr[j] { g.joints[j.rawValue] = Pt(x: p.x + 10, y: p.y) } }
            return g
        }
        let r = try XCTUnwrap(SwingAnalyzer.analyze(f))
        let i = r.phases.impact
        let ideal = try XCTUnwrap(IdealPose.target(for: i, frames: f, report: r))
        XCTAssertEqual(ideal.hips?.x ?? 0, f[r.phases.address].hips?.x ?? 1, accuracy: 0.01)
        XCTAssertEqual(IdealPose.signedBend(ideal, 1) ?? 0, IdealPose.signedBend(f[r.phases.address], 1) ?? 1, accuracy: 0.5)
    }
}

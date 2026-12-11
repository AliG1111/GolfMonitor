import XCTest

/// Synthetic face-on swing of a right-hander (target to image right), 120 samples per second.
/// Address 0–0.5 s, backswing 0.5–1.3 s, downswing 1.3–1.55 s, follow-through 1.55–1.95 s, still to 3 s.
func syntheticSwing(hipShiftAtImpact: Double = 30, headSwayAtTop: Double = 0,
                    downTheLine: Bool = false) -> [PoseFrame] {
    var out: [PoseFrame] = []
    let addressHands = Pt(x: 500, y: 900), top = Pt(x: 380, y: 400), finish = Pt(x: 640, y: 420)
    func lerp(_ a: Pt, _ b: Pt, _ t: Double) -> Pt { a + (b - a) * max(0, min(1, t)) }
    for i in 0..<360 {
        let t = Double(i) / 120
        let hands: Pt
        var hipX = 500.0, noseX = 500.0
        if t < 0.5 {
            hands = addressHands
        } else if t < 1.3 {
            let u = (t - 0.5) / 0.8
            hands = lerp(addressHands, top, u)
            noseX += headSwayAtTop * u
        } else if t < 1.55 {
            let u = (t - 1.3) / 0.25
            hands = lerp(top, Pt(x: 510, y: 900), u * u)
            hipX += hipShiftAtImpact * u
            noseX += headSwayAtTop * (1 - u)
        } else if t < 1.95 {
            hands = lerp(Pt(x: 510, y: 900), finish, (t - 1.55) / 0.4)
            hipX += hipShiftAtImpact
        } else {
            hands = finish
            hipX += hipShiftAtImpact + 20
        }
        let half = downTheLine ? 20.0 : 80.0
        var j: [Joint: Pt] = [
            .leftWrist: hands + Pt(x: 5, y: 0), .rightWrist: hands - Pt(x: 5, y: 0),
            .leftShoulder: Pt(x: 500 + half, y: 500), .rightShoulder: Pt(x: 500 - half, y: 500),
            .leftHip: Pt(x: hipX + half * 0.7, y: 800), .rightHip: Pt(x: hipX - half * 0.7, y: 800),
            .nose: Pt(x: noseX, y: 420),
            .leftAnkle: Pt(x: 600, y: 1150), .rightAnkle: Pt(x: 400, y: 1150),
            .leftElbow: hands + Pt(x: 40, y: -60),
        ]
        if downTheLine {
            j[.nose] = Pt(x: 560, y: 440)
            j[.leftShoulder] = Pt(x: 540, y: 520); j[.rightShoulder] = Pt(x: 500, y: 520)
        }
        out.append(PoseFrame(time: t, joints: j))
    }
    return out
}

final class SwingPhaseTests: XCTestCase {
    func testFindsPhases() throws {
        let f = syntheticSwing()
        let p = try XCTUnwrap(SwingPhaseDetector.detect(f))
        XCTAssertEqual(f[p.address].time, 0.5, accuracy: 0.06)
        XCTAssertEqual(f[p.top].time, 1.3, accuracy: 0.05)
        XCTAssertEqual(f[p.impact].time, 1.55, accuracy: 0.05)
        XCTAssertGreaterThan(f[p.finish].time, 1.85)
    }

    func testTooFewFrames() {
        XCTAssertNil(SwingPhaseDetector.detect(Array(syntheticSwing().prefix(5))))
    }

    func testTempoAboutThreeToOne() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing()))
        let tempo = try XCTUnwrap(r.metrics.first { $0.id == "tempo" })
        XCTAssertEqual(tempo.value, 3.2, accuracy: 0.5)
        XCTAssertEqual(tempo.rating, .good)
    }
}

final class SwingMetricTests: XCTestCase {
    func testDetectsFaceOnRightHander() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing()))
        XCTAssertEqual(r.view, .faceOn)
        XCTAssertEqual(r.handedness, .right)
    }

    func testGoodWeightShiftHasNoFault() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing(hipShiftAtImpact: 40)))
        let m = try XCTUnwrap(r.metrics.first { $0.id == "weightShift" })
        XCTAssertEqual(m.rating, .good)
        XCTAssertFalse(r.faults.contains(.noWeightShift))
    }

    func testHangingBackIsFlagged() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing(hipShiftAtImpact: -10)))
        XCTAssertEqual(r.faults.first, .noWeightShift)
    }

    func testHeadSwayIsFlagged() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing(headSwayAtTop: -80)))
        XCTAssertTrue(r.faults.contains(.headSway))
    }

    func testThreeDTurnMetrics() throws {
        let p3 = Pose3DSummary(shoulderTurn: 60, hipTurn: 45, leadElbowAtTop: 170)
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing(), pose3D: p3))
        XCTAssertTrue(r.faults.contains(.smallShoulderTurn))
        XCTAssertEqual(r.metrics.first { $0.id == "xFactor" }?.value ?? 0, 15, accuracy: 0.01)
        XCTAssertFalse(r.faults.contains(.bentLeadArm))
    }

    func testDownTheLineView() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing(downTheLine: true)))
        XCTAssertEqual(r.view, .downTheLine)
        XCTAssertEqual(r.handedness, .right)
        XCTAssertNotNil(r.metrics.first { $0.id == "posture" })
    }

    func testEveryFaultHasATip() {
        for f in Fault.allCases {
            let t = SwingTips.tip(for: f)
            XCTAssertFalse(t.title.isEmpty)
            XCTAssertFalse(t.drill.isEmpty)
        }
    }

    func testCodableRoundTrip() throws {
        let r = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing()))
        let data = try JSONEncoder().encode(r)
        XCTAssertEqual(try JSONDecoder().decode(SwingReport.self, from: data), r)
    }
}

import XCTest

final class BallFlightTests: XCTestCase {
    let ball = Pt(x: 500, y: 1000)

    /// Down-the-line path: starts at `startDeg` right of straight up, curving sideways by `curve` px per step².
    func path(startDeg: Double, curve: Double) -> [TrackPoint] {
        let a = startDeg * .pi / 180
        return (1...20).map { i in
            let s = Double(i)
            return TrackPoint(time: s / 240, x: ball.x + sin(a) * s * 20 + curve * s * s,
                              y: ball.y - cos(a) * s * 20)
        }
    }

    func testStraight() throws {
        let r = try XCTUnwrap(BallFlightMath.analyze(points: path(startDeg: 0, curve: 0), ball: ball,
                                                     view: .downTheLine, hand: .right))
        XCTAssertEqual(r.shape, "Straight")
        XCTAssertEqual(r.startDirection ?? 99, 0, accuracy: 0.5)
    }

    func testPushDraw() throws {
        let r = try XCTUnwrap(BallFlightMath.analyze(points: path(startDeg: 10, curve: -0.4), ball: ball,
                                                     view: .downTheLine, hand: .right))
        XCTAssertGreaterThan(r.startDirection ?? 0, 2)
        XCTAssertLessThan(r.curvePercent ?? 0, -4)
        XCTAssertTrue(r.shape.hasPrefix("Push"))
    }

    func testSliceForRightHander() throws {
        let r = try XCTUnwrap(BallFlightMath.analyze(points: path(startDeg: 0, curve: 3), ball: ball,
                                                     view: .downTheLine, hand: .right))
        XCTAssertTrue(r.shape.lowercased().contains("slice"), r.shape)
    }

    func testLeftHanderMirrors() {
        XCTAssertEqual(BallFlightMath.shapeName(startSide: -1, curveSide: 1, big: false, hand: .left), "Push draw")
        XCTAssertEqual(BallFlightMath.shapeName(startSide: 1, curveSide: -1, big: false, hand: .right), "Push draw")
    }

    func testFaceOnLaunchAndSpeed() throws {
        // 12° launch, ball 10 px across, 60 m/s => 60 / (0.04267 / 10) px/s.
        let pxPerSec = 60 / (BallFlightMath.ballDiameter / 10)
        let a = 12.0 * .pi / 180
        let pts = (0..<8).map { i -> TrackPoint in
            let t = Double(i) / 240
            return TrackPoint(time: t, x: ball.x + cos(a) * pxPerSec * t, y: ball.y - sin(a) * pxPerSec * t)
        }
        let r = try XCTUnwrap(BallFlightMath.analyze(points: pts, ball: ball, view: .faceOn, hand: .right,
                                                     ballDiameterPx: 10))
        XCTAssertEqual(r.launchAngle ?? 0, 12, accuracy: 0.1)
        XCTAssertEqual(r.ballSpeed ?? 0, 60, accuracy: 0.5)
    }

    func testPickTrajectoryNearBall() {
        let near = path(startDeg: 0, curve: 0)
        let far = near.map { TrackPoint(time: $0.time, x: $0.x + 400, y: $0.y) }
        let picked = BallFlightMath.pickTrajectory([far, near], ball: ball, notBefore: 0, maxStartDistance: 100)
        XCTAssertEqual(picked, near)
    }
}

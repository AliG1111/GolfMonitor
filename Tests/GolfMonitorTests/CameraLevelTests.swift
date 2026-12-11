import XCTest

final class CameraLevelTests: XCTestCase {
    func testLevelPhoneHasNoRoll() {
        XCTAssertEqual(CameraLevel.roll(gravityX: 0, gravityY: -1), 0, accuracy: 1e-9)
        XCTAssertEqual(CameraLevel.pitchUp(gravityZ: 0), 0, accuracy: 1e-9)
    }

    func testPitchUpWhenScreenFacesUpward() {
        // Camera pointing 30° up: gravity has a −z part of sin 30°.
        XCTAssertEqual(CameraLevel.pitchUp(gravityZ: -0.5), 30, accuracy: 1e-6)
    }

    func testRotatingByRollMakesTrueVerticalVertical() {
        // Phone tilted so true "down" appears 10° toward image right.
        let a = 10.0 * .pi / 180
        let roll = CameraLevel.roll(gravityX: sin(a), gravityY: -cos(a))
        XCTAssertEqual(roll, 10, accuracy: 1e-6)
        let top = Pt(x: 500, y: 500)
        let bottom = Pt(x: 500 + sin(a) * 300, y: 500 + cos(a) * 300)   // a plumb line as seen in the image
        let f = PoseFrame(time: 0, joints: [.nose: top, .root: bottom]).rotated(by: roll, around: top)
        XCTAssertEqual(f[.root]?.x ?? 0, 500, accuracy: 1e-6)
        XCTAssertEqual(f[.root]?.y ?? 0, 800, accuracy: 1e-6)
    }

    func testTiltedCameraGivesSameTempo() throws {
        let center = Pt(x: 540, y: 960)
        let tilted = syntheticSwing().map { $0.rotated(by: -8, around: center) }
        let r = try XCTUnwrap(SwingAnalyzer.analyze(tilted, cameraRoll: 8, imageSize: Pt(x: 1080, y: 1920)))
        let level = try XCTUnwrap(SwingAnalyzer.analyze(syntheticSwing()))
        XCTAssertEqual(r.phases, level.phases)
        XCTAssertEqual(r.metrics.first { $0.id == "weightShift" }?.value ?? 0,
                       level.metrics.first { $0.id == "weightShift" }?.value ?? 1, accuracy: 0.5)
    }
}

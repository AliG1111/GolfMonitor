import CoreMotion
import Observation

/// Live phone tilt from the motion sensors, for setting up a tripod on the ground.
@MainActor @Observable
final class LevelMeter {
    /// Side tilt in degrees (`CameraLevel.roll`), 0 = level.
    var roll: Double = 0
    /// Camera pointing up from horizontal, degrees.
    var pitchUp: Double = 0
    var available = false
    /// The front (screen-side) camera is in use.
    var frontCamera = true
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable else { return }
        available = true
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.roll = CameraLevel.roll(gravityX: g.x, gravityY: g.y, frontCamera: self.frontCamera)
                self.pitchUp = CameraLevel.pitchUp(gravityZ: g.z, frontCamera: self.frontCamera)
            }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }
}

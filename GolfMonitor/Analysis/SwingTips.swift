import Foundation

struct Tip: Equatable {
    var title: String
    /// What the fault does to the shot.
    var why: String
    /// One practice drill.
    var drill: String
}

enum SwingTips {
    static func tip(for fault: Fault) -> Tip {
        switch fault {
        case .noWeightShift:
            return Tip(title: "Get your weight onto your lead side",
                       why: "Your hips haven't moved toward the target by impact. Hanging back causes thin and fat shots and a weak, high slice.",
                       drill: "Step-through drill: hit soft half swings and let your trail foot step toward the target after impact, like a baseball hitter.")
        case .hipSlide:
            return Tip(title: "Turn your hips, don't slide them",
                       why: "Your hips slide well past your lead foot. That leaves the club behind you and causes blocks and hooks.",
                       drill: "Put an alignment stick upright just outside your lead hip. Swing so your hip turns away from the stick instead of bumping it.")
        case .earlyExtension:
            return Tip(title: "Keep your hips back through impact",
                       why: "Your hips move toward the ball in the downswing (early extension). The arms get stuck, causing blocks, flips and toe strikes.",
                       drill: "Set up with your backside just touching a wall or chair. Make slow swings and keep your trail glute on the wall until after impact.")
        case .lossOfPosture:
            return Tip(title: "Keep your spine angle into impact",
                       why: "You stand up as you swing down. The low point moves, which causes thin and topped shots.",
                       drill: "Hit half shots holding your chest down over the ball. Feel your belt buckle face the ball at impact, then let it rise in the follow-through.")
        case .headSway:
            return Tip(title: "Turn around a steady head",
                       why: "Your head drifts sideways during the swing. That moves the bottom of your swing and makes contact inconsistent.",
                       drill: "Have a friend hold a club shaft lightly against the top of your head, or film against a door frame. Make swings without leaving the line.")
        case .hipSway:
            return Tip(title: "Turn, don't sway, on the backswing",
                       why: "Your hips slide away from the target going back instead of turning. You then have to slide back to the ball, which costs power and contact.",
                       drill: "Put a ball under the outside of your trail foot. Make backswings feeling the pressure stay on the inside of that foot.")
        case .headAheadAtImpact:
            return Tip(title: "Keep your head behind the ball",
                       why: "Your head moves toward the target before impact. It steepens the swing and causes pulls, slices and divots that are too deep.",
                       drill: "Hit shots while looking at the back of the ball until after it's gone. Feel your head stay put as your chest turns.")
        case .overTheTop:
            return Tip(title: "Swing from the inside (you're coming over the top)",
                       why: "On the way down your hands move out toward the ball, above your backswing path. That makes an out-to-in path: pulls, slices and glancing contact.",
                       drill: "Put a headcover just outside the ball, on the far side of the target line. Make swings that miss it. Start down by dropping your hands toward your trail pocket before you turn.")
        case .tooInToOut:
            return Tip(title: "Your path is too far in-to-out",
                       why: "Your hands come down well inside your backswing path and then swing out. A little in-to-out is good, but this much causes blocks to the right and hooks (mirror that for a left-hander).",
                       drill: "Lay an alignment stick on the target line. Swing so the club's path after impact runs along the stick, turning your chest through to the target instead of throwing your hands out.")
        case .smallShoulderTurn:
            return Tip(title: "Make a fuller shoulder turn",
                       why: "Your shoulders turn less than about 80°. A short turn costs distance and usually makes the arms take over.",
                       drill: "Cross a club over your chest and turn until the shaft points at the ball, with your back to the target. Then swing to the same feel.")
        case .bentLeadArm:
            return Tip(title: "Keep width in your lead arm",
                       why: "Your lead arm bends a lot at the top. The swing gets shorter and less repeatable.",
                       drill: "Make backswings with a towel tucked under your lead armpit, pushing your hands away from your chest to keep the arc wide.")
        case .noTiltAtImpact:
            return Tip(title: "Stay behind the ball at impact",
                       why: "Your upper body is level with or ahead of your hips at impact. The club comes in steep, especially with the driver.",
                       drill: "At address, tilt so your trail shoulder is lower. Hold that tilt at impact by keeping your head behind the ball.")
        case .headRise:
            return Tip(title: "Keep your head level",
                       why: "Your head rises before impact. Standing up pulls the club up, which causes thin shots and tops.",
                       drill: "Practise with your eyes fixed on a coin under the ball. Keep looking at the coin until after the ball is gone.")
        case .headDip:
            return Tip(title: "Don't dip down into the ball",
                       why: "Your head drops in the downswing. That moves the low point down and causes fat shots.",
                       drill: "Make swings with a club shaft just touching the top of your head (a friend holds it). Don't push into it.")
        case .posture:
            return Tip(title: "Set a good athletic posture",
                       why: "Your spine bend at address is outside the usual 25–45°. Too upright or too hunched both limit your turn.",
                       drill: "Stand tall, hold a club along your spine, and hinge from the hips until it touches your head, upper back and tailbone. Flex your knees slightly.")
        case .rushedBackswing:
            return Tip(title: "Slow down your backswing",
                       why: "Your backswing is too quick compared with your downswing. Good players are near 3 : 1. A rushed backswing upsets sequence and contact.",
                       drill: "Count \"one-two\" to the top and \"three\" at impact. Or use a metronome app at about 75 bpm: takeaway, top, impact on the beats.")
        case .slowBackswing:
            return Tip(title: "Keep the backswing flowing",
                       why: "Your backswing is slow compared with your downswing. A very slow, deliberate takeaway often leads to a jerky transition.",
                       drill: "Start with a small forward press and swing back in rhythm to a \"one-two-three\" count with a smooth change of direction.")
        case .poorFinish:
            return Tip(title: "Finish on your lead foot",
                       why: "Your hips are still behind your lead foot at the finish, so your weight stayed back.",
                       drill: "Hold every finish for three seconds, with your belt buckle facing the target and your trail toe the only part of that foot on the ground.")
        }
    }
}

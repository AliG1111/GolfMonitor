# Golf Monitor: iPhone swing analyser and ball tracer, built without a Mac

Film a swing in slow motion on your iPhone. The app finds your body in every frame, picks out **address, top, impact and finish**, measures your tempo and key positions, and gives you **one thing to work on first, with a drill**. It can also **trace the ball**: from behind (down the line) it shows the start direction and the curve (draw, fade, push, pull…), and from face-on it estimates launch angle and a rough ball speed.

You need: a Windows PC, an iPhone on iOS 17 or later (an iPhone 12 Pro or newer is best for 240 fps and 3D pose), a USB cable, a free GitHub account, and a short tripod that sits on the ground.

## What it measures

| Camera view | Swing checks | Ball |
|---|---|---|
| **Face-on** (phone facing your chest) | Tempo (backswing : downswing), head sway, head at impact, hip sway, hip shift toward the target, spine tilt at impact, balance at finish, lead arm at top, shoulder and hip turn and X-factor (3D pose) | Launch angle, rough ball speed (mph, km/h) |
| **Down the line** (behind your hands, aimed at the target) | Tempo, spine bend at address, posture kept to impact, early extension (hips toward the ball), head rise or dip, **swing path: in-to-out, neutral or out-to-in**, turn (3D pose) | Start line, curve, shot shape (push draw, fade, slice…) |

**Swing path** is judged from your hands: at hip height, where they pass on the way down compared with the way back. Coming down farther from your body (over the top) is out-to-in; coming down closer is in-to-out. A camera can't see the clubface or reliably track the club, so this is the hand path, which usually matches the club path. Pair it with the ball tracer: the start line mostly shows face angle, the curve shows face versus path.

**Target overlay:** in the video review, your body is green and a cyan "target" shows the same body with the measured faults corrected (hips kept back or shifted to the target, head steady, spine angle held), plus a dashed cyan hand path to swing down on. Down the line, if you've tapped the ball, a cyan plane line runs from the ball through your hands at address. Turn the corrected posture and the swing path lines on or off separately with the **Corrected posture** and **Swing path** buttons under the video; the app remembers your choice.

Each measurement is rated green, orange or red. The worst faults come with a plain-English reason and a practice drill.

**Limits of one phone camera:** it can't measure spin, true carry, club path or face angle in degrees the way a radar or dual-camera launch monitor can. Angles from down the line are on-screen directions, not exact degrees, and ball speed from face-on is a rough estimate scaled by the ball's size in the picture.

## How it works

- **Capture:** AVFoundation records with the front (screen-side) camera by default, or the back camera, at its highest frame rate up to 1080p (front: 120 fps; back: 240 fps on recent iPhones). The saved video is unmirrored.
- **Swing:** Vision's `VNDetectHumanBodyPoseRequest` finds 17 joints. In a long clip, a quick pass finds the swing, then up to 450 frames around it are analysed. The hand path finds the phases. `VNDetectHumanBodyPose3DRequest` measures shoulder and hip turn at address and top.
- **Ball:** Vision's `VNDetectTrajectoriesRequest` looks for small objects moving on a curved path after impact. The app keeps the path that starts at the ball you tapped. If it can't find one, use **Trace by hand**: step frame by frame and tap the ball.
- Everything runs on the phone. Nothing is uploaded.

## Step 1: build the app in the cloud

1. Open the repo's **Actions** tab. If asked, click **I understand my workflows, go ahead and enable them**.
2. Pick **Build iOS app**, then **Run workflow**. Builds also run for every pull request and every push to `main`.
3. Wait for both jobs to go green (about 5–10 minutes): **unsigned-ipa** builds the app, and **unit-tests** checks the swing and ball maths.
4. Open the run, scroll to **Artifacts** and download `GolfMonitor-unsigned-ipa-N`. Unzip it to get `GolfMonitor-unsigned-N.ipa`.

A public repo gets free macOS build minutes. A private repo gets about 200 macOS minutes a month (roughly 20 builds).

## Step 2: install with Sideloadly (free Apple ID)

If Sideloadly already works on your PC, just do steps 3 and 5.

1. Install **iTunes** (the version from apple.com, not the Microsoft Store one) and **Sideloadly** (sideloadly.io) on the PC.
2. Plug in the iPhone, unlock it and tap **Trust**.
3. In Sideloadly, drag in the `.ipa`, enter your Apple ID and click **Start**.
4. On the iPhone: **Settings › General › VPN & Device Management**, tap your Apple ID and **Trust**. On iOS 16 and later, also turn on **Settings › Privacy & Security › Developer Mode** and restart.
5. A free Apple ID signature lasts **7 days**. Re-run Sideloadly to refresh it; your saved swings stay. A free Apple ID can have at most 3 sideloaded apps at a time.

## Step 3: film and analyse

1. Put the phone in portrait on a **short tripod on the ground**, about 3.5–4 m (12 ft) away, with the **screen facing you**. The app films with the front (screen-side) camera, so you can see yourself and the guide lines before you swing. The preview is mirrored like a mirror, but the saved video isn't, so left and right are real.
   - Use the level readout: keep **Level** green (no side tilt) and tilt the phone **up** just enough (about 5–20°) that your head and the club at the top stay below the top line, with your feet and the ball on the bottom line.
   - **Face-on:** square to your chest, ball in the middle of the frame.
   - **Down the line:** behind your hands, pointing at the target. From the ground the ball flies against the sky, which helps the tracer.
   - The app saves the tilt with each swing and levels the pose before measuring. The upward view makes your torso look more bent, so the posture range is wider than the usual 25–45°.
2. Tap **Film a swing**, check your position on screen, press record, walk to the ball and hit. Walk back and press stop. The app finds the swing inside the clip, so the walking doesn't matter.
   - **Front camera:** up to 120 fps on most iPhones. That's plenty for the swing (about 30 frames in a downswing), but the ball blurs more, so the tracer is less reliable and face-on ball speed is rougher.
   - **Back camera:** 240 fps for sharper ball tracking, but you can't see the screen while you line up. Turn the phone around so the back faces you.
   - Switch with **Front: see yourself / Back: sharper ball** at the top of the camera screen. The app remembers your choice, saves which camera and frame rate each swing used, and handles both the same way. Rule of thumb: front for swing practice, back for ball flight.
3. Tap **Analyse swing**. Use **Address / Top / Impact / Finish** to jump between positions, and **¼ speed** or the frame buttons to study it.
4. For the ball: open **Ball flight**, tap **Tap the ball**, mark your target (down the line), then **Trace automatically**, or **Trace by hand** if the automatic trace misses.

You can also import a video from Photos. For a Camera-app slow-mo, choose how it was filmed (120 or 240 fps) so the timing is right.

Saved swings live in *Files › On My iPhone › Golf Monitor › Sessions*, one folder per swing with `Video.mov` and `Session.json`.

## Folder layout

```
project.yml                     XcodeGen spec (the .xcodeproj is generated on the build Mac)
Support/Info.plist              Permissions and app settings
GolfMonitor/App/                App entry, home screen, filming tips
GolfMonitor/Capture/            Slow-motion camera recorder
GolfMonitor/Analysis/           Pose types, phase detection, metrics, tips, Vision video analysis
GolfMonitor/Ball/               Ball-flight maths and Vision trajectory tracking
GolfMonitor/Results/            Swing screen: video with overlays, results, ball tracer
GolfMonitor/Storage/            Session folders and Session.json
Tests/GolfMonitorTests/         Unit tests for the pure maths (run in the cloud build)
.github/workflows/ios-build.yml Cloud build and tests
```

## Roadmap

- LiDAR distance calibration (true metres per pixel for ball speed and positions).
- Club tracking (shaft plane, club path) with a custom Core ML model.
- Side-by-side comparison with a previous swing, and progress over time.
- Live mode: automatic recording triggered by the swing, and voice feedback at the range.

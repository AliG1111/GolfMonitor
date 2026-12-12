import SwiftUI

struct BallSection: View {
    @Bindable var model: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Camera view", selection: $model.ballView) {
                ForEach(CameraView.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: model.ballView) { _, _ in model.recomputeBall() }

            Text(model.ballView == .downTheLine
                 ? "Down the line shows the start direction and curve (draw, fade, push, pull)."
                 : "Face-on estimates launch angle and ball speed. Keep the phone square to the ball's path.")
                .font(.footnote).foregroundStyle(.secondary)

            if model.record.camera == "front" {
                Label("Filmed with the front camera\(model.record.recordedFPS.map { String(format: " at %.0f fps", $0) } ?? ""). The ball blurs more than at 240 fps, so if the automatic trace misses, trace by hand. Use the back camera for ball work.",
                      systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            step(1, done: model.record.ball != nil, title: "Mark the ball at address") {
                Button(model.record.ball == nil ? "Tap the ball" : "Mark again") { model.beginBallTap() }
                if let d = model.record.ballDiameterPx {
                    Text(String(format: "Ball is %.0f px across", d)).font(.caption).foregroundStyle(.secondary)
                }
            }
            if model.ballView == .downTheLine {
                step(2, done: model.record.target != nil, title: "Optional: mark your target") {
                    Button(model.record.target == nil ? "Tap the target" : "Mark again") { model.tapMode = .target }
                    Text("Without a target, straight up the screen is the target line.").font(.caption).foregroundStyle(.secondary)
                }
            }
            step(model.ballView == .downTheLine ? 3 : 2, done: model.record.ballPath != nil, title: "Trace the flight") {
                HStack {
                    Button("Trace automatically") { model.traceBall() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.record.ball == nil || model.busy != nil)
                    if model.tapMode == .manualTrace {
                        Button("Done (\(model.manualPoints.count))") { model.finishManualTrace() }.buttonStyle(.bordered)
                    } else {
                        Button("Trace by hand") { model.beginManualTrace() }
                            .buttonStyle(.bordered).disabled(model.record.ball == nil)
                    }
                }
                if model.record.report == nil {
                    Text("Tip: analyse the swing first so the search starts at impact.").font(.caption).foregroundStyle(.secondary)
                }
            }

            if let b = model.record.ballReport { report(b) }
        }
    }

    private func step<Content: View>(_ n: Int, done: Bool, title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(n).circle")
                .foregroundStyle(done ? Theme.accent : .secondary).font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                content()
            }
        }
    }

    private func report(_ b: BallFlightReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(b.shape).font(.title2.bold())
            HStack {
                if let s = b.startDirection {
                    Stat(label: "Start line", value: String(format: "%.0f° %@", abs(s), s >= 0 ? "right" : "left"))
                }
                if let c = b.curvePercent {
                    Stat(label: "Curve", value: String(format: "%.0f%% %@", abs(c), c >= 0 ? "right" : "left"))
                }
                if let l = b.launchAngle { Stat(label: "Launch", value: String(format: "%.0f°", l)) }
                if let v = b.ballSpeed {
                    Stat(label: "Ball speed", value: String(format: "%.0f mph", v * 2.23694))
                    Stat(label: "", value: String(format: "%.0f km/h", v * 3.6))
                }
            }
            Text(b.advice).font(.subheadline)
            Text(model.record.ballPathIsManual == true ? "Traced by hand." : "Traced automatically.")
                .font(.caption).foregroundStyle(.secondary)
            Text(b.view == .downTheLine
                 ? "Angles are measured on screen from behind the ball, so they show direction, not exact degrees."
                 : "Speed is scaled from the ball's size in the picture and is a rough estimate. Spin and carry need a radar launch monitor.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Clear trace", role: .destructive) { model.clearBall() }.font(.footnote)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
    }
}

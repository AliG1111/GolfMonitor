import SwiftUI

struct SessionView: View {
    @State private var model: SessionModel
    @State private var tab = 0
    @State private var slow = true

    init(record: SessionRecord) { _model = State(initialValue: SessionModel(record: record)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VideoStage(model: model)
                    .frame(height: 430)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(alignment: .top) { tapBanner }
                transport
                phaseChips
                if model.record.report != nil { overlayLegend }
                Picker("Section", selection: $tab) {
                    Text("Swing").tag(0)
                    Text("Ball flight").tag(1)
                }
                .pickerStyle(.segmented)
                if let busy = model.busy {
                    VStack(alignment: .leading) {
                        Text(busy).font(.subheadline)
                        ProgressView(value: model.progress)
                    }
                    .padding().background(.thinMaterial, in: .rect(cornerRadius: 12))
                }
                if let e = model.errorText {
                    Text(e).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
                if tab == 0 { SwingSection(model: model) } else { BallSection(model: model) }
            }
            .padding()
        }
        .navigationTitle(model.record.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    @ViewBuilder private var tapBanner: some View {
        let text: String? = switch model.tapMode {
        case .none: nil
        case .ball: "Tap the ball"
        case .target: "Tap your target (a flag or a point far down the line)"
        case .manualTrace: "Tap the ball. The video steps one frame after each tap (\(model.manualPoints.count) so far)"
        }
        if let text {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Theme.flag, in: Capsule()).padding(8)
        }
    }

    private var transport: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { model.currentTime }, set: { model.seek(video: $0) }),
                   in: 0...max(model.duration, 0.01))
            HStack {
                Button { model.step(-1) } label: { Image(systemName: "backward.frame.fill") }
                    .accessibilityLabel("Back one frame")
                Spacer()
                Button { model.togglePlay(slow: slow) } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 40))
                }
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                Toggle("¼ speed", isOn: $slow).toggleStyle(.button).font(.caption)
                Spacer()
                Button { model.step(1) } label: { Image(systemName: "forward.frame.fill") }
                    .accessibilityLabel("Forward one frame")
            }
            .font(.title2)
            Text(String(format: "%.3f s real time", model.realTime)
                 + (model.record.camera.map { " · \($0) camera" } ?? "")
                 + (model.record.recordedFPS.map { String(format: " · %.0f fps", $0) } ?? ""))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    /// Green = you; cyan = target. Two buttons turn the corrected posture and the swing path lines on and off.
    private var overlayLegend: some View {
        HStack(spacing: 8) {
            Label("You", systemImage: "figure.stand").foregroundStyle(.green).font(.caption.weight(.semibold))
            Spacer()
            Toggle(isOn: $model.showTargetPose) {
                Label("Corrected posture", systemImage: "figure.stand")
            }
            .toggleStyle(.button).tint(Theme.target)
            Toggle(isOn: $model.showTargetPath) {
                Label("Swing path", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            }
            .toggleStyle(.button).tint(Theme.target)
        }
        .font(.caption.weight(.semibold))
    }

    @ViewBuilder private var phaseChips: some View {
        if let p = model.record.report?.phases {
            HStack {
                ForEach([("Address", p.address), ("Top", p.top), ("Impact", p.impact), ("Finish", p.finish)], id: \.0) { item in
                    Button(item.0) { model.jump(to: item.1) }
                        .buttonStyle(.bordered).font(.caption.weight(.semibold))
                }
            }
        }
    }
}

struct SwingSection: View {
    @Bindable var model: SessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let r = model.record.report {
                summary(r)
                let faults = r.faults
                if let first = faults.first {
                    TipCard(tip: SwingTips.tip(for: first), headline: "Work on this first")
                }
                ForEach(Array(faults.dropFirst().prefix(3)), id: \.self) { f in
                    TipCard(tip: SwingTips.tip(for: f), headline: nil)
                }
                if faults.isEmpty {
                    Label("No faults found in what this camera angle can see. Nice swing!", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
                Text("Measurements").font(.headline)
                ForEach(r.metrics) { MetricRow(metric: $0) }
                Picker("Camera view", selection: Binding(get: { r.view }, set: { model.setView($0) })) {
                    ForEach(CameraView.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button("Analyse again") { model.analyzeSwing() }.disabled(model.busy != nil)
                if r.view == .faceOn {
                    Text("Swing path (in-to-out or out-to-in) needs a down-the-line video: film from behind your hands, aimed at the target.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Cyan shows a target: your body with the measured faults corrected (hips, head, spine) and the hand path to swing down on. Turn each on or off with Corrected posture and Swing path under the video. Swing Path comes from your hands, not the clubface.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Positions come from Apple's body-pose detection on a single camera, so treat values as estimates. Turn angles use 3D pose and are rougher.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Finds address, top, impact and finish, then checks tempo, sway, weight shift, posture, turn and arm structure.")
                    .foregroundStyle(.secondary)
                Button { model.analyzeSwing() } label: {
                    Label("Analyse swing", systemImage: "figure.golf").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy != nil)
            }
        }
    }

    private func summary(_ r: SwingReport) -> some View {
        let tempo = r.metrics.first { $0.id == "tempo" }
        let f = model.record.frames ?? []
        let path = r.metrics.first { $0.id == "path" }
        return HStack(spacing: 10) {
            Stat(label: "View", value: r.view.title)
            if let path { Stat(label: "Path", value: SwingPath.label(path.value)) }
            Stat(label: "Golfer", value: r.handedness.title)
            if let tempo { Stat(label: "Tempo", value: String(format: "%.1f : 1", tempo.value)) }
            if f.indices.contains(r.phases.impact) {
                Stat(label: "Downswing", value: String(format: "%.2f s", r.phases.downswing(f)))
            }
        }
    }
}

struct Stat: View {
    var label: String
    var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TipCard: View {
    var tip: Tip
    var headline: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let headline { Text(headline).font(.caption.weight(.bold)).foregroundStyle(Theme.accent) }
            Text(tip.title).font(.headline)
            Text(tip.why).font(.subheadline)
            Label(tip.drill, systemImage: "figure.golf").font(.subheadline).foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(headline == nil ? Color(.secondarySystemBackground) : Theme.flag.opacity(0.18), in: .rect(cornerRadius: 12))
    }
}

struct MetricRow: View {
    var metric: Metric
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Circle().fill(Theme.color(metric.rating)).frame(width: 10, height: 10)
                .accessibilityLabel(metric.rating.rawValue)
            VStack(alignment: .leading) {
                Text(metric.name).font(.subheadline)
                Text("Target \(metric.target)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(metric.id == "path" ? SwingPath.label(metric.value)
                 : String(format: "%.0f", metric.value) + (metric.unit.hasPrefix(":") ? "" : " ") + short(metric.unit))
                .font(.subheadline.monospacedDigit().weight(.semibold))
        }
    }
    private func short(_ u: String) -> String {
        if metric.id == "tempo" { return "" }
        return u.hasPrefix("%") ? "%" : u
    }
}

import AVFoundation
import SwiftUI

/// Full-screen slow-motion recorder. Saves a new session and calls `onFinish` with its id.
struct CaptureView: View {
    var onFinish: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var camera = CameraController()
    @State private var fps: Double?
    @State private var recording = false
    @State private var started: Date?
    @State private var errorText: String?
    @State private var saving = false
    @State private var showGuide = true
    @State private var level = LevelMeter()
    @AppStorage("useFrontCamera") private var useFront = true
    @State private var previewDevice: AVCaptureDevice?
    @State private var showHelp = false
    /// Tilt captured when recording started.
    @State private var recordedRoll: Double?
    @State private var recordedPitch: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { g in
                // The recorded frame is portrait 9:16; show it whole and draw the guides inside it.
                let r = AVMakeRect(aspectRatio: CGSize(width: 9, height: 16), insideRect: CGRect(origin: .zero, size: g.size))
                ZStack(alignment: .topLeading) {
                    CameraPreview(session: camera.session, device: previewDevice)
                    if showGuide { guide(r) }
                }
            }
            .ignoresSafeArea()
            VStack {
                HStack {
                    Button("Close") { camera.stop(); dismiss() }
                        .buttonStyle(.borderedProminent).tint(.black.opacity(0.6))
                        .disabled(recording)
                    Spacer()
                    if let fps { Text("\(Int(fps.rounded())) fps").font(.headline.monospacedDigit()).padding(8)
                        .background(.black.opacity(0.6), in: Capsule()).foregroundStyle(.white) }
                    Button { showGuide.toggle() } label: { Image(systemName: "squareshape.split.2x2.dotted") }
                        .buttonStyle(.borderedProminent).tint(.black.opacity(0.6))
                        .accessibilityLabel("Show framing guide")
                    Button { showHelp = true } label: { Image(systemName: "questionmark") }
                        .buttonStyle(.borderedProminent).tint(.black.opacity(0.6))
                        .accessibilityLabel("How to set up")
                }
                .padding([.horizontal, .top])
                Picker("Camera", selection: Binding(get: { useFront }, set: { if $0 != useFront { switchCamera() } })) {
                    Text("Front: see yourself").tag(true)
                    Text("Back: sharper ball").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(recording || fps == nil)
                .padding(.horizontal)
                .background(.black.opacity(0.35), in: .rect(cornerRadius: 8))
                .padding(.horizontal)
                if !recording { levelReadout.padding(.top, 4) }
                Spacer()
                if let errorText {
                    Text(errorText).foregroundStyle(.white).padding().background(.red.opacity(0.8), in: .rect(cornerRadius: 12))
                }
                if recording, let started {
                    TimelineView(.periodic(from: started, by: 0.1)) { ctx in
                        Text(String(format: "%.1f s", ctx.date.timeIntervalSince(started)))
                            .font(.title3.monospacedDigit()).foregroundStyle(.white)
                    }
                } else {
                    Text((useFront ? "Fit between the lines, press record, walk to the ball" : "Line up, press record")
                         + " · build " + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))
                        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.55), in: Capsule())
                }
                recordButton.padding(.bottom, 24)
            }
            if saving { ProgressView("Saving…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) }
        }
        .task { await setUp() }
        .onAppear { level.start() }
        .onDisappear { camera.stop(); level.stop() }
        .sheet(isPresented: $showHelp) { setupHelp.presentationDetents([.medium]) }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// Ground-level framing inside the video area `r`: head below the top line, feet and ball on the bottom line.
    private func guide(_ r: CGRect) -> some View {
        let top = r.minY + r.height * 0.16, bottom = r.minY + r.height * 0.78
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: r.midX, y: top)); p.addLine(to: CGPoint(x: r.midX, y: bottom))
                p.move(to: CGPoint(x: r.minX + r.width * 0.08, y: bottom)); p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: bottom))
                p.move(to: CGPoint(x: r.minX + r.width * 0.25, y: top)); p.addLine(to: CGPoint(x: r.maxX - r.width * 0.25, y: top))
            }
            .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
            guideLabel("Head below this line").position(x: r.midX, y: top + 14)
            guideLabel("Feet and ball on this line").position(x: r.midX, y: bottom - 14)
        }
        .allowsHitTesting(false)
    }

    private func guideLabel(_ s: String) -> some View {
        Text(s).font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2).background(.black.opacity(0.45), in: Capsule())
    }

    private var setupHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Setting up").font(.title3.bold())
            Label("Short tripod on the ground, 3.5–4 m (12 ft) away, phone upright.", systemImage: "camera")
            Label("Front camera: screen facing you, so you can check you fit between the lines. Back camera: 240 fps for a sharper ball, but line up first.", systemImage: "arrow.triangle.2.circlepath.camera")
            Label("Keep Side tilt at 0 (Level) and tilt the phone up about 5–20°.", systemImage: "level")
            Label("Face-on: square to your chest. Down the line: behind your hands, aimed at the target.", systemImage: "figure.golf")
            Label("Press record, walk to the ball and swing. The app finds the swing in the clip.", systemImage: "record.circle")
        }
        .font(.subheadline)
        .padding()
    }

    /// Side tilt should be near 0; the camera should point up a little (about 5–20°) from the ground.
    @ViewBuilder private var levelReadout: some View {
        if level.available {
            let sideOK = abs(level.roll) <= 2
            let upOK = (-2...25).contains(level.pitchUp)
            HStack(spacing: 14) {
                Label(sideOK ? "Level" : String(format: "Side tilt %.0f°", abs(level.roll)),
                      systemImage: sideOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(sideOK ? .green : .orange)
                Label(String(format: "Up %.0f°", level.pitchUp), systemImage: upOK ? "checkmark.circle.fill" : "arrow.up.circle")
                    .foregroundStyle(upOK ? .green : .orange)
            }
            .font(.footnote.weight(.semibold).monospacedDigit())
            .padding(8).background(.black.opacity(0.6), in: Capsule())
        }
    }

    private var recordButton: some View {
        Button {
            recording ? stop() : start()
        } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4).frame(width: 78, height: 78)
                RoundedRectangle(cornerRadius: recording ? 8 : 33)
                    .fill(.red).frame(width: recording ? 34 : 66, height: recording ? 34 : 66)
            }
        }
        .disabled(fps == nil || saving)
        .accessibilityLabel(recording ? "Stop recording" : "Start recording")
    }

    private func setUp() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { errorText = CaptureError.notAllowed.localizedDescription; return }
        default:
            errorText = CaptureError.notAllowed.localizedDescription
            return
        }
        configureCamera()
    }

    private func configureCamera() {
        fps = nil
        level.frontCamera = useFront
        camera.configure(position: useFront ? .front : .back) { result in
            switch result {
            case .success(let f): fps = f; previewDevice = camera.device; camera.start()
            case .failure(let e): errorText = e.localizedDescription
            }
        }
    }

    private func switchCamera() {
        useFront.toggle()
        configureCamera()
    }

    private func start() {
        errorText = nil
        recording = true
        started = Date()
        recordedRoll = level.available ? level.roll : nil
        recordedPitch = level.available ? level.pitchUp : nil
        UIApplication.shared.isIdleTimerDisabled = true
        camera.startRecording { result in
            recording = false
            started = nil
            UIApplication.shared.isIdleTimerDisabled = false
            switch result {
            case .success(let url): save(url)
            case .failure(let e): errorText = e.localizedDescription
            }
        }
    }

    private func stop() { camera.stopRecording() }

    private func save(_ url: URL) {
        saving = true
        do {
            var r = try SessionStore.create(video: url, move: true, slowMotionFactor: 1,
                                            cameraRoll: recordedRoll, cameraPitchUp: recordedPitch)
            r.camera = useFront ? "front" : "back"
            r.recordedFPS = fps
            try SessionStore.save(r)
            camera.stop()
            onFinish(r.id)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
        saving = false
    }
}

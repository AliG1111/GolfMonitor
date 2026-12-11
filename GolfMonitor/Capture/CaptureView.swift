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
    @State private var previewGeneration = 0
    /// Tilt captured when recording started.
    @State private var recordedRoll: Double?
    @State private var recordedPitch: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: camera.session, generation: previewGeneration)
            if showGuide { guide }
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
                    levelReadout
                    Text(useFront
                         ? "Screen facing you on a short tripod on the ground, 3.5–4 m (12 ft) away. Check you fit between the lines, press record, then walk to the ball. Face-on: square to your chest. Down the line: behind your hands, aimed at the target."
                         : "Back camera: 240 fps for sharper ball tracking, but you can't see the screen. Line it up first, then press record.")
                        .font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(10).background(.black.opacity(0.55), in: .rect(cornerRadius: 10)).padding(.horizontal)
                }
                recordButton.padding(.bottom, 24)
            }
            if saving { ProgressView("Saving…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) }
        }
        .task { await setUp() }
        .onAppear { level.start() }
        .onDisappear { camera.stop(); level.stop() }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    /// Ground-level framing: feet and ball low in the frame, head and hands at the top well inside it.
    private var guide: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Path { p in
                p.move(to: CGPoint(x: w / 2, y: h * 0.10))
                p.addLine(to: CGPoint(x: w / 2, y: h * 0.90))
                p.move(to: CGPoint(x: w * 0.1, y: h * 0.86))
                p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.86))
                p.move(to: CGPoint(x: w * 0.25, y: h * 0.18))
                p.addLine(to: CGPoint(x: w * 0.75, y: h * 0.18))
            }
            .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
            Text("Feet and ball on this line").font(.caption2).foregroundStyle(.white.opacity(0.85))
                .position(x: w / 2, y: h * 0.86 + 12)
            Text("Head below this line").font(.caption2).foregroundStyle(.white.opacity(0.85))
                .position(x: w / 2, y: h * 0.18 - 12)
        }
        .allowsHitTesting(false)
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
            case .success(let f): fps = f; camera.start(); previewGeneration += 1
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

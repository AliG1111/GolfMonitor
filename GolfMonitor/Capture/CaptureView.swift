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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: camera.session)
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
                .padding()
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
                    Text("Tripod at hip height. Face-on: square to your chest. Down the line: behind your hands, aimed at the target.")
                        .font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(10).background(.black.opacity(0.55), in: .rect(cornerRadius: 10)).padding(.horizontal)
                }
                recordButton.padding(.bottom, 24)
            }
            if saving { ProgressView("Saving…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) }
        }
        .task { await setUp() }
        .onDisappear { camera.stop() }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    private var guide: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: g.size.width / 2, y: g.size.height * 0.12))
                p.addLine(to: CGPoint(x: g.size.width / 2, y: g.size.height * 0.88))
                p.move(to: CGPoint(x: g.size.width * 0.1, y: g.size.height * 0.80))
                p.addLine(to: CGPoint(x: g.size.width * 0.9, y: g.size.height * 0.80))
            }
            .stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
            Text("Feet and ball near this line").font(.caption2).foregroundStyle(.white.opacity(0.8))
                .position(x: g.size.width / 2, y: g.size.height * 0.80 + 12)
        }
        .allowsHitTesting(false)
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
        camera.configure { result in
            switch result {
            case .success(let f): fps = f; camera.start()
            case .failure(let e): errorText = e.localizedDescription
            }
        }
    }

    private func start() {
        errorText = nil
        recording = true
        started = Date()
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
            let r = try SessionStore.create(video: url, move: true, slowMotionFactor: 1)
            camera.stop()
            onFinish(r.id)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
        saving = false
    }
}

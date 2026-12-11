import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A movie picked from Photos, copied to a temporary file.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: dst)
            return PickedMovie(url: dst)
        }
    }
}

struct HomeView: View {
    @State private var sessions: [SessionRecord] = []
    @State private var path: [String] = []
    @State private var showCapture = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var pendingImport: URL?
    @State private var importing = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    header
                    Button { showCapture = true } label: {
                        Label("Film a swing", systemImage: "video.circle.fill").font(.headline)
                    }
                    PhotosPicker(selection: $pickerItem, matching: .videos) {
                        Label("Import a video from Photos", systemImage: "photo.on.rectangle")
                    }
                    if importing { ProgressView("Importing…") }
                    if let errorText { Text(errorText).foregroundStyle(.red).font(.footnote) }
                }
                Section("Your swings") {
                    if sessions.isEmpty {
                        Text("Nothing yet. Film a swing or import one.").foregroundStyle(.secondary)
                    }
                    ForEach(sessions) { s in
                        NavigationLink(value: s.id) { row(s) }
                    }
                    .onDelete(perform: delete)
                }
                Section {
                    FilmingTips()
                } header: {
                    Text("How to film")
                } footer: {
                    Text("Golf Monitor " + AppVersion.text)
                }
            }
            .navigationTitle("Golf Monitor")
            .navigationDestination(for: String.self) { id in
                if let r = SessionStore.load(id) { SessionView(record: r) } else { Text("This swing was deleted.") }
            }
            .onAppear(perform: reload)
            .fullScreenCover(isPresented: $showCapture) {
                CaptureView { id in reload(); path.append(id) }
            }
            .onChange(of: pickerItem) { _, item in if let item { load(item) } }
            .confirmationDialog("How was this video filmed?", isPresented: Binding(
                get: { pendingImport != nil }, set: { if !$0 { cancelImport() } }), titleVisibility: .visible) {
                Button("Normal speed") { finishImport(1) }
                Button("Slow-mo, 120 fps (plays 4× slower)") { finishImport(4) }
                Button("Slow-mo, 240 fps (plays 8× slower)") { finishImport(8) }
                Button("Cancel", role: .cancel) { cancelImport() }
            } message: {
                Text("Timing (tempo, ball speed) needs the real speed. The video plays at 30–60 fps, so it may be a slow-motion clip.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Film. Analyse. Fix one thing.").font(.title2.bold()).foregroundStyle(Theme.fairway)
            Text("Records in slow motion, checks your body positions and tempo, and traces the ball.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func row(_ s: SessionRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(s.displayTitle).font(.body.weight(.semibold))
            HStack(spacing: 8) {
                if let r = s.report {
                    Text(r.view.title)
                    if let t = r.metrics.first(where: { $0.id == "tempo" }) { Text(String(format: "Tempo %.1f : 1", t.value)) }
                    if let f = r.faults.first { Text(SwingTips.tip(for: f).title).lineLimit(1) }
                } else {
                    Text("Not analysed yet")
                }
                if let b = s.ballReport { Text(b.shape) }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func reload() { sessions = SessionStore.all() }

    private func delete(_ offsets: IndexSet) {
        for i in offsets { try? SessionStore.delete(sessions[i].id) }
        reload()
    }

    private func load(_ item: PhotosPickerItem) {
        importing = true
        errorText = nil
        Task {
            defer { importing = false; pickerItem = nil }
            do {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { return }
                let info = try await VideoInfo.load(AVURLAsset(url: movie.url))
                if info.fps >= 100 {
                    // A real high-frame-rate file: its timestamps are already real time.
                    finishImport(1, url: movie.url)
                } else {
                    pendingImport = movie.url
                }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func finishImport(_ factor: Double, url: URL? = nil) {
        guard let src = url ?? pendingImport else { return }
        pendingImport = nil
        do {
            let r = try SessionStore.create(video: src, move: true, slowMotionFactor: factor)
            reload()
            path.append(r.id)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func cancelImport() {
        if let u = pendingImport { try? FileManager.default.removeItem(at: u) }
        pendingImport = nil
    }
}

struct FilmingTips: View {
    private let tips: [(String, String)] = [
        ("camera", "Put the phone on a short tripod on the ground, screen facing you, 3.5–4 m (12 ft) away. Keep it level side to side and tilt it up just enough to fit your head and club."),
        ("record.circle", "Press record, walk to the ball and swing. The app finds the swing in the clip, so walking there and back doesn't matter."),
        ("person.fill", "Face-on: the phone faces your chest, square to the target line. Best for sway, weight shift and tilt."),
        ("arrow.up.forward", "Down the line: behind your hands, pointing at the target. Best for posture, early extension and the ball's start line and curve."),
        ("figure.golf", "Keep your whole body, the club and the ball in the frame. Film in bright light."),
        ("circle.dotted", "For the ball tracer, leave sky above you in the frame and keep the phone still until the ball lands."),
    ]
    var body: some View {
        ForEach(tips, id: \.1) { t in
            Label(t.1, systemImage: t.0).font(.subheadline)
        }
    }
}

import Foundation

/// Everything saved for one filmed swing. Stored as `Session.json` next to the video.
struct SessionRecord: Codable, Identifiable, Equatable {
    /// Folder name, `Swing_yyyy-MM-dd_HHmmss`.
    var id: String
    var date: Date
    var videoFileName: String
    /// Video seconds per real second: 1 for real time, 8 for a 240 fps clip played back at 30 fps.
    var slowMotionFactor: Double
    var title: String?
    /// Camera side tilt (degrees, `CameraLevel.roll`) and upward tilt when filmed in the app; nil for imports.
    var cameraRoll: Double?
    var cameraPitchUp: Double?
    /// "front" or "back" when filmed in the app; nil for imports.
    var camera: String?
    /// Frame rate the app recorded at.
    var recordedFPS: Double?

    // Swing analysis
    var frames: [PoseFrame]?
    var report: SwingReport?
    var pose3D: Pose3DSummary?
    var viewOverride: CameraView?

    // Ball flight (upright video pixels)
    var ball: Pt?
    var target: Pt?
    var ballDiameterPx: Double?
    var ballPath: [TrackPoint]?
    var ballPathIsManual: Bool?
    var ballReport: BallFlightReport?

    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

enum StoreError: LocalizedError {
    case noDocuments
    var errorDescription: String? { "The app's Documents folder is not available." }
}

enum SessionStore {
    static let recordName = "Session.json"

    static func root() throws -> URL {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw StoreError.noDocuments
        }
        let url = docs.appendingPathComponent("Sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func folder(_ id: String) throws -> URL { try root().appendingPathComponent(id, isDirectory: true) }

    static func videoURL(_ r: SessionRecord) throws -> URL { try folder(r.id).appendingPathComponent(r.videoFileName) }

    /// Creates a session folder and moves (or copies) the video into it.
    static func create(video: URL, move: Bool, slowMotionFactor: Double,
                       cameraRoll: Double? = nil, cameraPitchUp: Double? = nil) throws -> SessionRecord {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let now = Date()
        var id = "Swing_" + f.string(from: now)
        var n = 2
        while FileManager.default.fileExists(atPath: try folder(id).path) {
            id = "Swing_" + f.string(from: now) + "_\(n)"
            n += 1
        }
        let dir = try folder(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = video.pathExtension.isEmpty ? "mov" : video.pathExtension.lowercased()
        let name = "Video." + ext
        let dst = dir.appendingPathComponent(name)
        if move {
            try FileManager.default.moveItem(at: video, to: dst)
        } else {
            try FileManager.default.copyItem(at: video, to: dst)
        }
        var record = SessionRecord(id: id, date: now, videoFileName: name, slowMotionFactor: slowMotionFactor)
        record.cameraRoll = cameraRoll
        record.cameraPitchUp = cameraPitchUp
        try save(record)
        return record
    }

    static func save(_ r: SessionRecord) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(r)
        try data.write(to: try folder(r.id).appendingPathComponent(recordName), options: .atomic)
    }

    static func load(_ id: String) -> SessionRecord? {
        guard let url = try? folder(id).appendingPathComponent(recordName),
              let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(SessionRecord.self, from: data)
    }

    static func all() -> [SessionRecord] {
        guard let root = try? root(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
        return names.compactMap(load).sorted { $0.date > $1.date }
    }

    static func delete(_ id: String) throws {
        try FileManager.default.removeItem(at: try folder(id))
    }
}

import SwiftUI

@main
struct GolfMonitorApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
                .tint(Theme.accent)
        }
    }
}

enum AppVersion {
    /// "0.1 (build 10)": the cloud build number is the GitHub Actions run number.
    static var text: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (build \(b))"
    }
}

enum Theme {
    static let fairway = Color(red: 0.06, green: 0.30, blue: 0.20)
    static let accent = Color(red: 0.10, green: 0.55, blue: 0.33)
    static let flag = Color(red: 1.0, green: 0.82, blue: 0.20)
    /// Target posture and swing path in the review overlay.
    static let target = Color(red: 0.25, green: 0.85, blue: 1.0)

    static func color(_ r: Rating) -> Color {
        switch r {
        case .good: return .green
        case .watch: return .orange
        case .fix: return .red
        }
    }
}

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

enum Theme {
    static let fairway = Color(red: 0.06, green: 0.30, blue: 0.20)
    static let accent = Color(red: 0.10, green: 0.55, blue: 0.33)
    static let flag = Color(red: 1.0, green: 0.82, blue: 0.20)

    static func color(_ r: Rating) -> Color {
        switch r {
        case .good: return .green
        case .watch: return .orange
        case .fix: return .red
        }
    }
}

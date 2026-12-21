import SwiftUI

@main
struct MongleTimeApp: App {
    @StateObject private var store = AlarmStore()
    @StateObject private var scheduler = AlarmScheduler()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(scheduler)
                .tint(MongleTheme.ink)
        }
    }
}

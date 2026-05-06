import SwiftUI

@main
struct DoorUnlockApp2: App {
    init() {
           AppLogger.shared.info("DoorUnlockv2 v\(Build.version) starting")
       }
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(ProxyClient.shared)
        }
    }
}

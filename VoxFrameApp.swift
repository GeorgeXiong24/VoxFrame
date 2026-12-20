import SwiftUI

@main
struct VoxFrameApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.light)
                .task {
                    TextToSpeechService.shared.warmUpOfflineEngine()
                }
        }
    }
}

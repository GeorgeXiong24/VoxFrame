import SwiftUI

@main
struct PhotoChatMemoirApp: App {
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

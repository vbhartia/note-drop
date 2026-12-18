import SwiftUI
import UIKit

@main
struct NoteDropApp: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                // Same red as the game, so the areas around the notch and home bar match.
                Color(red: 0.902, green: 0.231, blue: 0.180).ignoresSafeArea()
                GameWebView()
            }
            // Keep the screen awake while Note Drop is open, so it never dims mid-song.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
}

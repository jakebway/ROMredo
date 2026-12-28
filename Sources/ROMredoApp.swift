import SwiftUI

@main
struct ROMredoApp: App {
    @State var model = AppModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Retro.accent)
        }
    }
}

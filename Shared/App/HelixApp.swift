// Helix: an app for exploring what AirPods can do. Entry point shared by the iPhone and Mac builds.
import SwiftUI

@main
struct HelixApp: App {
    @State private var app = AppModel()
    @AppStorage("menuBarIcon") private var menuBarIcon = true

    init() {
        #if os(macOS)
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--snapshot"), index + 1 < args.count {
            Snapshot.run(args[index + 1])
            exit(0)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            Group {
                if app.showProbe {
                    ProbeView(close: {
                        app.showProbe = false
                        app.start()
                        app.hub.head.start()
                    })
                } else {
                    RootView()
                }
            }
            .environment(app)
            .preferredColorScheme(.dark)
            .onAppear {
                let skip = ProcessInfo.processInfo.environment["HELIX_SKIP_PROBE"] != nil
                if !skip, !FileManager.default.fileExists(atPath: Diag.shared.fileURL.path) {
                    app.showProbe = true
                    app.media.reload()
                } else {
                    app.start()
                }
            }
            #if os(macOS)
            .frame(minWidth: 400, minHeight: 640)
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)
        #endif

        #if os(macOS)
        MenuBarExtra(isInserted: $menuBarIcon) {
            MenuPanel().environment(app)
        } label: {
            MenuLabel().environment(app)
        }
        .menuBarExtraStyle(.window)
        #endif
    }
}

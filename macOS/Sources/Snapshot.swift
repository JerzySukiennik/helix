// Renders the main screens to PNG files in an off-screen window, so layouts can be checked from the command line.
import SwiftUI
import AppKit

enum Snapshot {
    @MainActor
    static func run(_ directory: String) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Theme.still = true
        let app = AppModel()
        app.media.reload()
        let folder = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func shot(_ name: String, _ size: CGSize, wait: Double = 0.6) {
            let view = RootView()
                .environment(app)
                .frame(width: size.width, height: size.height)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: CGRect(x: -30000, y: -30000, width: size.width, height: size.height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(wait))
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
            }
            window.orderOut(nil)
            window.contentView = nil
        }

        if ProcessInfo.processInfo.environment["HELIX_ICON"] != nil {
            for (name, rounded) in [("icon-ios", false), ("icon-mac", true)] {
                let renderer = ImageRenderer(content: IconArt(rounded: rounded))
                renderer.scale = 1
                if let image = renderer.cgImage {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
                }
            }
            return
        }

        let phone = CGSize(width: 414, height: 818)
        let desk = CGSize(width: 1080, height: 760)
        let only = ProcessInfo.processInfo.environment["HELIX_SHOTS"]?.split(separator: ",").map(String.init)
        func wanted(_ name: String) -> Bool { only == nil || only!.contains(name) }

        if wanted("lab") {
            shot("lab-phone", phone)
            if wanted("mac") { shot("lab-mac", desk) }
        }
        for tab in [Tab.show, .cockpit] where wanted(tab.rawValue) {
            app.tab = tab
            shot("\(tab.rawValue)-phone", phone)
            if wanted("mac") { shot("\(tab.rawValue)-mac", desk) }
        }
        app.tab = .lab
        for toy in Toy.allCases where wanted(toy.rawValue) {
            app.openToy = toy
            app.revealed = true
            shot("\(toy.rawValue)-phone", phone, wait: 2.2)
            if wanted("mac") { shot("\(toy.rawValue)-mac", desk, wait: 1.6) }
            app.openToy = nil
            app.hub.clearScene()
        }
    }
}

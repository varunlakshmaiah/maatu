import AppKit
import SwiftUI

/// `Maatu --snapshot <dir>` renders every screen in light and dark to PNG files, for design review without
/// Screen Recording permission or Xcode previews. Screens that read the gateway show its real data.
@MainActor
enum Snapshots {
    static func run(into directory: String) async {
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sample = Date().addingTimeInterval(-90)
        let screens: [(String, AnyView, CGSize)] = [
            ("postmark", AnyView(HStack(spacing: 30) {
                Postmark(destination: "WhatsApp", date: sample, size: 180, caption: "ಕನ್ನಡ")
                Postmark(destination: "Slack", date: sample, size: 56, caption: "ENGLISH")
                Postmark(destination: "Terminal", date: sample, size: 34)
            }.padding(30).paper()), CGSize(width: 520, height: 260)),
            ("indicator-listening", AnyView(Pill(state: .listening("English · Mail"))), CGSize(width: 520, height: 90)),
            ("indicator-writing", AnyView(Pill(state: .writing)), CGSize(width: 520, height: 90)),
            ("indicator-delivered", AnyView(Pill(state: .delivered("Slack", sample))), CGSize(width: 520, height: 90)),
            ("indicator-held", AnyView(Pill(state: .held("Offline: the gateway is unreachable"))), CGSize(width: 520, height: 100)),
            ("panel", AnyView(MenuPanel(open: { _ in })), CGSize(width: 340, height: 620)),
            ("welcome", AnyView(WelcomeView {}), CGSize(width: 560, height: 640)),
            ("settings", AnyView(SettingsView()), CGSize(width: 560, height: 560)),
        ] + Library.Section.allCases.map { section in
            ("library-\(section.rawValue)", AnyView(SectionPreview(section: section)), CGSize(width: 980, height: 640))
        }

        for (name, view, size) in screens {
            for dark in [false, true] {
                let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -4000, y: 0), size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.titlebarAppearsTransparent = true
                window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
                window.orderFrontRegardless()
                // Long enough for gateway reads and first layout.
                try? await Task.sleep(for: .milliseconds(name.hasPrefix("library") || name == "panel" ? 2500 : 400))
                guard let content = window.contentView, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { continue }
                content.cacheDisplay(in: content.bounds, to: rep)
                let file = folder.appendingPathComponent("mac-\(name)-\(dark ? "dark" : "light").png")
                try? rep.representation(using: .png, properties: [:])?.write(to: file)
                window.orderOut(nil)
                print("wrote \(file.path)")
            }
        }
    }
}

/// The Library window opened on one section.
private struct SectionPreview: View {
    let section: Library.Section
    var body: some View {
        LibraryView().onAppear { Library.shared.section = section }
    }
}

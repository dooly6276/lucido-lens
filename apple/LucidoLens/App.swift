import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct LucidoLensApp: App {
    @State private var model: LensModel
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    #endif

    init() {
        FirebaseSetup.configure()
        let m = LensModel()
        _model = State(initialValue: m)
        #if os(macOS)
        MacAppDelegate.model = m
        #endif
        if CommandLine.arguments.contains("-selftest") {
            #if os(macOS)
            // Headless runs must not take the keyboard from whoever is using the Mac (11-28).
            NSApplication.shared.setActivationPolicy(.prohibited)
            #endif
            SelfTest.start()
        }
        Demo.apply(to: m)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                #if os(macOS)
                .frame(minWidth: 520, minHeight: 640)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 640, height: 820)
        #endif
    }
}

#if os(macOS)
/// Mac Services menu: select text in any app, then Services > Translate and explain with
/// Lucido Lens. The Mac counterpart of the Chrome extension's right-click menu.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var model: LensModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    @objc func explainText(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pboard.string(forType: .string), !text.isEmpty else { return }
        Task { @MainActor in
            NSApp.activate()
            MacAppDelegate.model?.explainIncoming(text)
        }
    }
}
#endif

import SwiftUI
import AppKit

@main
struct CarreteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = Library()
    @StateObject private var downloads = DownloadManager()
    @StateObject private var session = PlayerSession()

    var body: some Scene {
        Window("Carrete", id: "main") {
            ContentView()
                .environmentObject(library)
                .environmentObject(downloads)
                .environmentObject(session)
                .tint(Palette.xenon)
                .frame(minWidth: 940, minHeight: 540)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 740)
        .commands {
            CommandGroup(replacing: .sidebar) {
                SidebarCommand()
            }
        }
    }
}

struct SidebarCommand: View {
    @AppStorage("sidebarHidden") private var sidebarHidden = false

    var body: some View {
        Button(sidebarHidden ? "Mostrar carpetas" : "Ocultar carpetas") {
            sidebarHidden.toggle()
        }
        .keyboardShortcut("s", modifiers: [.command, .control])
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Necesario cuando se ejecuta con `swift run`, fuera de un .app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// Dos colores con nombre; el resto es del sistema.
enum Palette {
    /// Luz de proyector: foco, acción principal.
    static let xenon = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.27, green: 0.80, blue: 0.85, alpha: 1)
            : NSColor(srgbRed: 0.03, green: 0.46, blue: 0.52, alpha: 1)
    })

    /// Progreso de descarga y archivos guardados en disco.
    static let ambar = Color(red: 0.93, green: 0.62, blue: 0.10)
}

import AppKit
import SwiftUI

enum PlaybackKey: Equatable {
    case escape, playPause, mute, fullScreen
    case seek(Int), volume(Int)

    init?(_ key: String, modifiers: NSEvent.ModifierFlags = []) {
        guard modifiers.intersection([.command, .option, .control, .shift]).isEmpty else { return nil }
        switch key.lowercased() {
        case "\u{1b}": self = .escape
        case " ", "k": self = .playPause
        case "m": self = .mute
        case "f": self = .fullScreen
        case "j": self = .seek(-10)
        case "l": self = .seek(10)
        case "\u{f702}": self = .seek(-5)
        case "\u{f703}": self = .seek(5)
        case "\u{f700}": self = .volume(5)
        case "\u{f701}": self = .volume(-5)
        default: return nil
        }
    }

    var repeats: Bool {
        switch self {
        case .volume, .seek: return true
        default: return false
        }
    }
}

/// El monitor solo existe mientras se muestra el reproductor, nunca fuera de Carrete.
struct PlaybackKeys: ViewModifier {
    @EnvironmentObject private var session: PlayerSession
    @State private var monitor: Any?
    let goBack: () -> Void

    func body(content: Content) -> some View {
        content.onAppear {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard let window = event.window, window.isKeyWindow,
                      window === NSApp.mainWindow || window === session.view?.window,
                      window.attachedSheet == nil, window.sheetParent == nil, NSApp.modalWindow == nil,
                      !(window.firstResponder is NSTextView),
                      let text = event.charactersIgnoringModifiers,
                      let key = PlaybackKey(text, modifiers: event.modifierFlags)
                else { return event }
                if event.isARepeat && !key.repeats { return nil }
                return session.handle(key, in: window, goBack: goBack) ? nil : event
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

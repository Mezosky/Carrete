import SwiftUI
import WebKit
import AVKit

/// Cómo se encuadra el video dentro del reproductor.
enum VideoFit: String, CaseIterable, Identifiable {
    case fit, fill, zoom125, zoom150, zoom200

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fit: return "Ajustar"
        case .fill: return "Llenar"
        case .zoom125: return "125 %"
        case .zoom150: return "150 %"
        case .zoom200: return "200 %"
        }
    }

    var zoom: Double {
        switch self {
        case .fit, .fill: return 1
        case .zoom125: return 1.25
        case .zoom150: return 1.5
        case .zoom200: return 2
        }
    }
}

/// Dueña del reproductor actual. La vista (WKWebView o AVPlayerView) vive aquí y no en
/// SwiftUI, así se puede pasar de la ventana principal a la flotante sin recargar el video.
@MainActor
final class PlayerSession: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var itemID: UUID?
    @Published private(set) var isFloating = false

    @Published var fit: VideoFit = .fit {
        didSet {
            UserDefaults.standard.set(fit.rawValue, forKey: "videoFit")
            applyPresentation()
        }
    }
    @Published var enhanceColor = false {
        didSet {
            UserDefaults.standard.set(enhanceColor, forKey: "enhanceColor")
            applyPresentation()
        }
    }
    @Published var upscale = false {
        didSet {
            UserDefaults.standard.set(upscale, forKey: "upscale")
            applyPresentation()
        }
    }

    private(set) var view: NSView?

    private var kind: LinkKind = .web
    private var fallbackURL: URL?
    private var usedFallback = false
    private var pendingSeek: Double = 0
    private var lastSavedPosition: Double = -1
    private var timer: Timer?
    private var videoSize: CGSize?
    private weak var library: Library?
    private let panel = FloatingPanel()

    override init() {
        super.init()
        let defaults = UserDefaults.standard
        fit = VideoFit(rawValue: defaults.string(forKey: "videoFit") ?? "") ?? .fit
        enhanceColor = defaults.bool(forKey: "enhanceColor")
        upscale = defaults.bool(forKey: "upscale")
        panel.onClose = { [weak self] in
            self?.isFloating = false
        }
    }

    /// El zoom por porcentaje, el reescalado y el realce de color se aplican dentro de la
    /// página, así que solo existen para los reproductores web.
    var supportsWebPresentation: Bool {
        kind != .media
    }

    // MARK: Cargar y detener

    func load(_ item: LinkItem, blockers: Blockers, library: Library, startAt: Double? = nil) {
        guard item.id != itemID else { return }
        teardown()

        self.library = library
        kind = item.isDownloaded ? .media : item.kind
        pendingSeek = startAt ?? item.resumePoint
        lastSavedPosition = pendingSeek

        let newView: NSView
        switch kind {
        case .dailymotion:
            fallbackURL = item.url
            let url = item.videoID.map {
                LinkResolver.playerURL(forVideoID: $0, startTime: pendingSeek)
            } ?? item.url
            newView = makeWebView(url: url, rules: blockers.player, blackBackground: true)
        case .web:
            fallbackURL = nil
            newView = makeWebView(url: item.url, rules: blockers.web, blackBackground: false)
        case .media:
            fallbackURL = nil
            newView = makeMediaView(url: item.playableURL)
        }

        view = newView
        itemID = item.id
        applyPresentation()
        if isFloating {
            panel.show(newView, title: item.title)
        }
        startTimer()
    }

    func stop() {
        if let id = itemID, let player = (view as? AVPlayerView)?.player {
            let position = player.currentTime().seconds
            let duration = player.currentItem?.duration.seconds ?? 0
            if position.isFinite, player.currentItem?.status == .readyToPlay {
                library?.setPosition(id, duration > 0 && position > duration - 20 ? 0 : position)
            }
        }
        teardown()
        itemID = nil
        if isFloating {
            panel.hide()
            isFloating = false
        }
    }

    func setFloating(_ floating: Bool, title: String) {
        guard let view else { return }
        if floating {
            panel.show(view, title: title)
            isFloating = true
        } else {
            panel.hide()
            isFloating = false
        }
    }

    private func teardown() {
        timer?.invalidate()
        timer = nil
        if let web = view as? WKWebView {
            web.navigationDelegate = nil
            web.uiDelegate = nil
            web.stopLoading()
            web.loadHTMLString("", baseURL: nil)   // corta el audio
        }
        if let media = view as? AVPlayerView {
            media.player?.pause()
            media.player = nil
        }
        view?.removeFromSuperview()
        view = nil
        usedFallback = false
        pendingSeek = 0
        videoSize = nil
        panel.setAspect(nil)
    }

    // MARK: Teclado

    func handle(_ key: PlaybackKey, in window: NSWindow, goBack: () -> Void) -> Bool {
        let web = view as? WKWebView
        if key == .escape || key == .fullScreen {
            // El modo de pantalla completa propio de WebKit o AVKit gestiona su salida.
            if let web, web.fullscreenState != .notInFullscreen { return false }
            if !isFloating, let host = view?.window, host !== NSApp.mainWindow { return false }
            if isFloating {
                guard key == .escape else { return false }
                setFloating(false, title: "")
            } else if window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            } else if key == .escape {
                goBack()
            } else {
                guard kind != .web else { return false }
                window.toggleFullScreen(nil)
            }
            return true
        }
        if let player = (view as? AVPlayerView)?.player {
            switch key {
            case .playPause:
                if player.timeControlStatus == .paused { player.play() } else { player.pause() }
            case .seek(let delta):
                let position = player.currentTime().seconds
                guard position.isFinite else { return false }
                let duration = player.currentItem?.duration.seconds ?? .nan
                let target = min(max(0, position + Double(delta)), duration.isFinite ? duration : .infinity)
                player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero)
            case .volume(let delta):
                player.isMuted = false
                player.volume = min(1, max(0, player.volume + Float(delta) / 100))
            case .mute: player.isMuted.toggle()
            default: return false
            }
            return true
        }

        guard kind == .dailymotion, let web else { return false }
        let action: String
        switch key {
        case .playPause: action = "if(v.paused){v.play().catch(()=>{});}else{v.pause();}"
        case .seek(let delta): action = "v.currentTime=Math.max(0, v.currentTime + (\(delta)));"
        case .volume(let delta): action = "v.muted=false; v.volume=Math.min(1, Math.max(0, v.volume + (\(delta))/100));"
        case .mute: action = "v.muted=!v.muted;"
        default: return false
        }
        web.evaluateJavaScript("""
        (function(){
          const v=document.querySelector('video#video')||document.querySelector('video');
          if(!v||document.activeElement?.matches('input,textarea,[contenteditable]'))return;
          \(action)
        })()
        """)
        return true
    }

    // MARK: Vistas

    private func makeWebView(url: URL, rules: WKContentRuleList?, blackBackground: Bool) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        configuration.preferences.isElementFullscreenEnabled = true
        if let rules {
            configuration.userContentController.add(rules)
        }
        if blackBackground {
            let css = "var s=document.createElement('style');s.textContent='html,body{background:#000!important}';document.documentElement.appendChild(s);"
            configuration.userContentController.addUserScript(
                WKUserScript(source: css, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
        }

        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = !blackBackground
        if blackBackground {
            web.underPageBackgroundColor = .black
        }
        web.load(URLRequest(url: url))
        return web
    }

    private func makeMediaView(url: URL) -> AVPlayerView {
        let media = AVPlayerView()
        media.controlsStyle = .floating
        media.allowsPictureInPicturePlayback = true
        let player = AVPlayer(url: url)
        if pendingSeek > 0 {
            player.seek(to: CMTime(seconds: pendingSeek, preferredTimescale: 600))
            pendingSeek = 0
        }
        media.player = player
        player.play()
        return media
    }

    // MARK: Navegación web

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode >= 400,
           let fallbackURL, !usedFallback {
            // El player dejó de responder (p. ej. cambió su ID): carga la página normal del video.
            usedFallback = true
            DispatchQueue.main.async {
                webView.load(URLRequest(url: fallbackURL))
            }
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyPresentation()
    }

    /// Sin ventanas emergentes: los pop-ups se descartan.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }

    // MARK: Encuadre y mejora de imagen

    private func applyPresentation() {
        if let media = view as? AVPlayerView {
            media.videoGravity = fit == .fit ? .resizeAspect : .resizeAspectFill
            return
        }
        guard let web = view as? WKWebView else { return }

        // Con el reescalado activo, el lienzo WebGL se encarga del encuadre y el zoom.
        let objectFit = fit == .fill ? "cover" : "contain"
        let style = """
        (function(c){
          var d=document, s=d.getElementById('carrete-style');
          if(!s){ s=d.createElement('style'); s.id='carrete-style'; d.documentElement.appendChild(s); }
          var css='', rules=[];
          if(!c.upscale){
            if(c.fit!=='contain') rules.push('object-fit:'+c.fit+' !important');
            if(c.zoom!==1) rules.push('transform:scale('+c.zoom+') !important','transform-origin:50% 50% !important');
          }
          if(rules.length) css+='video{'+rules.join(';')+'}';
          if(c.color) css+='video,#carrete-upscale{filter:contrast(1.07) saturate(1.16) !important}';
          s.textContent=css;
          if(window.__carreteUpscale) window.__carreteUpscale.set({on:c.upscale,fit:c.fit,zoom:c.zoom});
        })({fit:'\(objectFit)',zoom:\(fit.zoom),color:\(enhanceColor),upscale:\(upscale)});
        """
        // El guion del reescalador se instala solo una vez por página.
        web.evaluateJavaScript(Upscaler.script + "\n" + style) { _, _ in }
    }

    // MARK: Retomar donde quedó

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    private func tick() {
        guard let id = itemID else { return }

        if let media = view as? AVPlayerView, let player = media.player {
            let position = player.currentTime().seconds
            let duration = player.currentItem?.duration.seconds ?? 0
            if let size = player.currentItem?.presentationSize {
                noteVideoSize(size)
            }
            if position.isFinite {
                record(id: id, position: position, duration: duration.isFinite ? duration : 0, didSeek: false)
            }
            return
        }

        // En el player de Dailymotion el contenido es <video id="video">; los otros son de anuncios.
        guard kind == .dailymotion, let web = view as? WKWebView else { return }
        let script = """
        (function(seek){
          var v=document.querySelector('video#video')||document.querySelector('video');
          if(!v||!isFinite(v.duration)||v.duration<=0) return null;
          if(seek>0 && v.currentTime<seek-3){ try{ v.currentTime=seek; }catch(e){} return [seek, v.duration, 1, v.videoWidth, v.videoHeight]; }
          return [v.currentTime, v.duration, 0, v.videoWidth, v.videoHeight];
        })(\(pendingSeek))
        """
        web.evaluateJavaScript(script) { [weak self] result, _ in
            guard let values = result as? [Double], values.count == 5 else { return }
            Task { @MainActor in
                self?.noteVideoSize(CGSize(width: values[3], height: values[4]))
                self?.record(id: id, position: values[0], duration: values[1], didSeek: values[2] == 1)
            }
        }
    }

    /// La ventana flotante toma la proporción del video, sin franjas negras.
    private func noteVideoSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != videoSize else { return }
        videoSize = size
        panel.setAspect(size)
    }

    private func record(id: UUID, position: Double, duration: Double, didSeek: Bool) {
        guard id == itemID else { return }
        if didSeek {
            pendingSeek = 0
            return
        }
        pendingSeek = 0
        guard abs(position - lastSavedPosition) >= 5 else { return }
        lastSavedPosition = position
        let nearEnd = duration > 0 && position > duration - 20
        library?.setPosition(id, nearEnd ? 0 : position)
    }
}

// MARK: - Ventana flotante

/// Panel siempre encima de las demás ventanas, en todos los escritorios.
@MainActor
final class FloatingPanel: NSObject, NSWindowDelegate {
    var onClose: (() -> Void)?
    private var panel: NSPanel?
    private var aspect: CGSize?

    /// Fija la proporción del panel a la del video (o la libera con nil).
    func setAspect(_ size: CGSize?) {
        aspect = size
        applyAspect()
    }

    private func applyAspect() {
        guard let panel else { return }
        guard let aspect, aspect.width > 0, aspect.height > 0 else {
            panel.contentResizeIncrements = NSSize(width: 1, height: 1)   // libera la proporción
            return
        }
        // Conserva el área aproximada y la esquina superior izquierda.
        let frame = panel.frame
        let area = max(frame.width * frame.height, 240 * 135)
        let ratio = aspect.width / aspect.height
        let height = max(120, (area / ratio).squareRoot())
        let width = height * ratio
        let origin = NSPoint(x: frame.minX, y: frame.maxY - height)
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true, animate: false)
        panel.contentAspectRatio = aspect
    }

    func show(_ view: NSView, title: String) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        applyAspect()
        panel.title = title
        if let content = panel.contentView, view.superview !== content {
            view.removeFromSuperview()
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 270),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .black
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 150, height: 120)
        panel.delegate = self

        if !panel.setFrameUsingName("CarreteFlotante"), let screen = NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.maxX - 480 - 24, y: area.minY + 24))
        }
        panel.setFrameAutosaveName("CarreteFlotante")
        return panel
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

// MARK: - Puente a SwiftUI

/// Contenedor que muestra la vista de la sesión dentro de la ventana principal.
struct PlayerHost: NSViewRepresentable {
    @ObservedObject var session: PlayerSession

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        guard !session.isFloating, let view = session.view else { return }
        if view.superview !== container {
            view.removeFromSuperview()
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
    }
}

import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var session: PlayerSession

    @State private var homeTab: HomeTab = .home
    @State private var startAt: Double?
    @State private var selectedLinkID: UUID?
    @State private var blockers = Blockers()
    @State private var blockersReady = false

    var body: some View {
        ZStack {
            HomeView(tab: $homeTab) { item, seconds in
                startAt = seconds
                selectedLinkID = item.id
            }
            .opacity(selectedLinkID == nil ? 1 : 0)
            .disabled(selectedLinkID != nil)
            .accessibilityHidden(selectedLinkID != nil)
            if let item = library.link(id: selectedLinkID) {
                detail(item)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            blockers = await Blockers.compile()
            blockersReady = true
            syncPlayer()
        }
        .onChange(of: selectedLinkID) { _, _ in
            syncPlayer()
        }
    }

    // MARK: Detalle

    /// Carga en la sesión el link seleccionado (o la detiene si no hay ninguno).
    private func syncPlayer() {
        guard blockersReady else { return }
        if let item = library.link(id: selectedLinkID) {
            session.load(item, blockers: blockers, library: library, startAt: startAt)
            startAt = nil
        } else {
            session.stop()
        }
    }

    private func detail(_ item: LinkItem) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if session.isFloating {
                    VStack(spacing: 10) {
                        Text("Playing in a floating window")
                            .font(.system(size: 15, weight: .semibold))
                            .fontWidth(.expanded)
                            .foregroundStyle(.white)
                        Button("Bring Back") {
                            session.setFloating(false, title: item.title)
                        }
                    }
                } else if session.itemID == item.id {
                    PlayerHost(session: session)
                }
            }
            DetailBar(item: item) { selectedLinkID = nil }
        }
        .background(.black)
        .modifier(PlaybackKeys { selectedLinkID = nil })
    }
}

// MARK: - Barra bajo el reproductor

struct DetailBar: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadManager
    @EnvironmentObject private var session: PlayerSession
    let item: LinkItem
    let goBack: () -> Void

    @State private var renaming = false
    @State private var titleDraft = ""

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Button(action: goBack) { Label("Back", systemImage: "chevron.left") }
                .buttonStyle(.borderless)
                .keyboardShortcut("[", modifiers: .command)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .fontWidth(.expanded)
                    .lineLimit(2)
                    .onTapGesture(count: 2) { startRenaming() }
                    .help("Double-click to edit the title")
                Text(subtitle)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(downloads.errors[item.id] == nil ? Color.secondary : Color.red)
                    .lineLimit(downloads.errors[item.id] == nil ? 1 : 3)
                    .help(subtitle)
            }
            Spacer(minLength: 4)
            actions
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
        .alert("Edit Title", isPresented: $renaming) {
            TextField("Title", text: $titleDraft)
            Button("Save Title") { library.rename(item.id, to: titleDraft) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func startRenaming() {
        titleDraft = item.title
        renaming = true
    }

    private var subtitle: String {
        if let error = downloads.errors[item.id] {
            return "Download failed. \(error)"
        }
        if let fraction = downloads.progress[item.id] {
            if fraction >= 0.99 { return "Saving file…" }
            return fraction > 0 ? "Downloading \(Int(fraction * 100))%" : "Downloading…"
        }
        var parts: [String] = []
        if let author = item.author, !author.isEmpty { parts.append(author) }
        if let position = item.position, position > 5 {
            let watched = Format.duration(Int(position))
            parts.append(item.duration.map { "\(watched) of \(Format.duration($0))" } ?? "Watched to \(watched)")
        } else if let duration = item.duration {
            parts.append(Format.duration(duration))
        }
        if item.isDownloaded { parts.append("Saved to Movies/Carrete") }
        return parts.joined(separator: ", ")
    }

    private var actions: some View {
        HStack(spacing: 4) {
            DownloadButton(item: item)
                .labelStyle(.iconOnly)
                .font(.system(size: 17))
                .foregroundStyle(item.isDownloaded ? Palette.ambar : Palette.xenon)

            Button {
                session.setFloating(!session.isFloating, title: item.title)
            } label: {
                Image(systemName: session.isFloating ? "pip.exit" : "pip.enter")
            }
            .help(session.isFloating ? "Return to this window" : "Play in a floating window")

            Menu {
                Picker("Video Size", selection: $session.fit) {
                    ForEach(VideoFit.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.inline)
                Divider()
                Toggle("GPU Upscaling", isOn: $session.upscale)
                    .disabled(!session.supportsWebPresentation)
                Toggle("Enhance Color", isOn: $session.enhanceColor)
                    .disabled(!session.supportsWebPresentation)
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Video size and picture settings")

            Menu {
                Button("Edit Title…") { startRenaming() }
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
                }
                Button("Open in Browser") {
                    NSWorkspace.shared.open(item.url)
                }
                if item.isDownloadable || item.isDownloaded {
                    Divider()
                    DownloadButton(item: item)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions")
        }
        .buttonStyle(.borderless)
        .menuStyle(.borderlessButton)
        .font(.system(size: 15))
    }
}

/// La misma acción se ofrece bajo el reproductor y en los menús.
struct DownloadButton: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadManager
    let item: LinkItem

    var body: some View {
        if downloads.progress[item.id] != nil {
            Button("Cancel Download", systemImage: "xmark.circle") {
                downloads.cancel(item.id)
            }
            .help("Cancel Download")
        } else if item.isDownloaded {
            Button("Show in Finder", systemImage: "folder.fill") {
                NSWorkspace.shared.activateFileViewerSelecting([item.playableURL])
            }
            .help("Show in Finder")
        } else if item.isDownloadable {
            let title = downloads.errors[item.id] == nil ? "Download" : "Retry Download"
            Button(title, systemImage: "arrow.down.circle.fill") {
                downloads.start(item, library: library)
            }
            .help(title + " to Movies/Carrete")
        }
    }
}

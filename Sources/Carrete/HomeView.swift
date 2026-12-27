import SwiftUI
import AVFoundation

enum HomeTab { case home, library, downloads }

struct HomeView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadManager
    @Binding var tab: HomeTab
    @State private var filter: Shelf = .all
    let play: (LinkItem, Double?) -> Void

    @State private var searching = false
    @State private var query = ""
    @FocusState private var searchFocus: Bool
    @State private var adding = false
    @State private var link = ""
    @State private var notice: String?
    @State private var chosen: UUID?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let margin = (width * 0.044).rounded()
            let columns = max(4, Int(width / 230))
            let all = library.links(in: .all)
            let watching = all.filter { $0.resumePoint > 0 }.sorted {
                ($0.lastPlayedAt ?? $0.addedAt) > ($1.lastPlayedAt ?? $1.addedAt)
            }
            VStack(spacing: 0) {
                header.padding(.horizontal, margin)
                ScrollView {
                    if tab != .home || searching {
                        LibraryView(tab: tab, shelf: $filter, query: query, columns: columns,
                                    add: { adding = true }, play: play)
                            .padding(.horizontal, margin)
                    } else if let item = library.link(id: chosen) ?? watching.first ?? all.first {
                        let others = all.filter { $0.id != item.id }
                        let continuing = watching.filter { $0.id != item.id }
                        let recent = others.filter { $0.resumePoint == 0 }
                        let scenes = item.isDownloaded && (item.duration ?? 0) >= 30
                        VStack(alignment: .leading, spacing: 0) {
                            spotlight(item, width: width, margin: margin)
                                .frame(height: scenes || !others.isEmpty
                                       ? max(308, min(proxy.size.height * 0.60, width * 0.52))
                                       : max(320, proxy.size.height - 64))
                            VStack(alignment: .leading, spacing: 30) {
                                if !continuing.isEmpty {
                                    shelf("Seguir viendo", items: continuing, columns: columns)
                                }
                                if !recent.isEmpty {
                                    shelf("Agregados recientemente", items: recent, columns: columns)
                                }
                                if scenes {
                                    SceneStrip(item: item, columns: columns) { play(item, $0) }
                                        .id(item.id)
                                }
                            }
                            .padding(.horizontal, margin)
                            .padding(.bottom, 28)
                        }
                    } else {
                        ContentUnavailableView {
                            Label("Tu biblioteca de videos", systemImage: "film.stack")
                        } description: {
                            Text("Guarda tu primer enlace para verlo aquí.")
                        } actions: {
                            Button("Agregar enlace") { adding = true }
                                .buttonStyle(HomeActionStyle(primary: true))
                        }
                        .frame(height: proxy.size.height - 64)
                    }
                }
                .id(tab)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .onChange(of: library.links.map(\.lastPlayedAt)) { previous, current in
            if previous.count == current.count { chosen = nil }
        }
        .background {
            if !searching && tab != .home {
                Button("Volver a Inicio") { tab = .home }
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0).clipped().accessibilityHidden(true)
            }
        }
        .sheet(isPresented: $adding) { addSheet }
        .onChange(of: adding) { _, shown in
            if !shown { link = ""; notice = nil }
        }
    }

    private var header: some View {
        HStack(spacing: searching ? 16 : 28) {
            HStack(spacing: 7) {
                CarreteMark().frame(width: 33, height: 33)
                Text("Carrete").font(.system(size: 23, weight: .heavy)).tracking(-0.7)
            }
            .padding(.trailing, 12)
            Button("Inicio") { tab = .home; closeSearch() }
                .keyboardShortcut("1", modifiers: .command)
                .foregroundStyle(tab == .home ? .white : .white.opacity(0.68))
            Button("Biblioteca") { tab = .library; closeSearch() }
                .keyboardShortcut("2", modifiers: .command)
                .foregroundStyle(tab == .library ? .white : .white.opacity(0.68))
            Button("Descargas") { tab = .downloads; closeSearch() }
                .keyboardShortcut("3", modifiers: .command)
                .foregroundStyle(tab == .downloads ? .white : .white.opacity(0.68))
            Spacer(minLength: 0)
            if searching {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("Buscar por título o autor", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocus)
                        .onExitCommand { closeSearch() }
                        .task {
                            await Task.yield()
                            searchFocus = true
                        }
                    Button("Cerrar búsqueda", systemImage: "xmark.circle.fill") { closeSearch() }
                        .keyboardShortcut(.cancelAction)
                        .labelStyle(.iconOnly)
                }
                .padding(.horizontal, 12)
                .frame(width: 215, height: 34)
                .background(.white.opacity(0.12), in: Capsule())
            } else {
                Button("Buscar", systemImage: "magnifyingglass") { searching = true }
                    .font(.system(size: 17, weight: .medium))
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("f")
                    .help("Buscar (⌘F)")
            }
            Button { adding = true } label: {
                Label("Agregar enlace", systemImage: "plus")
                    .padding(.horizontal, 15)
                    .frame(height: 34)
                    .background(.white.opacity(0.13), in: Capsule())
            }
            .keyboardShortcut("n")
            .background {
                Button("") {
                    link = NSPasteboard.general.string(forType: .string) ?? ""
                    add()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .frame(width: 0, height: 0).clipped().accessibilityHidden(true)
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .buttonStyle(.plain)
        .frame(height: 64)
    }

    private func closeSearch() {
        query = ""
        searching = false
    }

    private var addSheet: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Agregar enlace").font(.title2.bold())
            HStack {
                TextField("Pega un enlace de video", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Pegar") { link = NSPasteboard.general.string(forType: .string) ?? "" }
            }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { adding = false }.keyboardShortcut(.cancelAction)
                Button("Agregar", action: add).keyboardShortcut(.defaultAction)
            }
        }
        .padding(26).frame(width: 460)
    }

    private func add() {
        guard let url = LinkResolver.normalize(link) else {
            notice = "Introduce un enlace válido."
            adding = true
            return
        }
        var folder: UUID?
        if tab == .library, case .folder(let id) = filter { folder = id }
        if let existing = library.links.first(where: { $0.url == url }) {
            chosen = existing.id
            tab = .home
        } else {
            chosen = library.add(url: url, folderID: folder)
            if tab != .library { tab = .home }
        }
        closeSearch()
        adding = false
        link = ""
    }

    private func spotlight(_ item: LinkItem, width: CGFloat, margin: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Cover(item: item)
                .frame(width: width * 0.65)
                .frame(width: width, alignment: .trailing)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .black, location: 0.35),
                        .init(color: .black.opacity(0.82), location: 0.45),
                        .init(color: .clear, location: 0.72)
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .clear, location: 0.19),
                        .init(color: .clear, location: 0.67),
                        .init(color: .black, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            VStack(alignment: .leading, spacing: 16) {
                Text(item.title)
                    .font(.system(size: min(56, width * 0.043), weight: .bold))
                    .tracking(-1.1)
                    .lineLimit(3)
                    .minimumScaleFactor(0.70)
                    .help(item.title)
                HStack(spacing: 14) {
                    if let author = item.author ?? item.url.host {
                        Text(author).lineLimit(1)
                    }
                    if let duration = item.duration { Text(Format.duration(duration)).fixedSize() }
                    if item.isDownloaded {
                        Label("Descargado", systemImage: "checkmark.circle.fill")
                            .fixedSize()
                    }
                }
                .foregroundStyle(.white.opacity(0.76))
                .font(.system(size: 14, weight: .medium))
                if let duration = item.duration, item.resumePoint > 0 {
                    HStack(spacing: 12) {
                        WatchProgress(item: item).frame(width: min(230, width * 0.21))
                        Text("Quedan \(Int(ceil((Double(duration) - item.resumePoint) / 60))) min")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        play(item, nil)
                    } label: {
                        Label(item.resumePoint > 0 ? "Continuar" : "Reproducir", systemImage: "play.fill")
                    }
                    .buttonStyle(HomeActionStyle(primary: true))
                    if item.resumePoint > 0 {
                        Button("Desde el principio", systemImage: "arrow.counterclockwise") { play(item, 0) }
                            .help("Reproducir desde el principio")
                            .labelStyle(.iconOnly)
                            .buttonStyle(HomeActionStyle())
                    }
                    DownloadButton(item: item)
                        .labelStyle(.iconOnly)
                        .buttonStyle(HomeActionStyle())
                    if let fraction = downloads.progress[item.id] {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                .padding(.top, 6)
                if let error = downloads.errors[item.id] {
                    Text(error).foregroundStyle(.red).lineLimit(2)
                }
            }
            .frame(width: width * 0.46, alignment: .leading)
            .padding(.leading, margin)
        }
        .id(item.id)
    }

    private func shelf(_ title: String, items: [LinkItem], columns: Int) -> some View {
        VideoRail(title: title, entries: items, columns: columns) { tile($0) }
    }

    private func tile(_ item: LinkItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { play(item, nil) } label: {
                Color(white: 0.08).aspectRatio(16/9, contentMode: .fit)
                    .overlay { Cover(item: item) }
                    .overlay(alignment: .bottom) { WatchProgress(item: item) }
                    .clipShape(.rect(cornerRadius: 10))
            }
            .buttonStyle(FilmButtonStyle())
            HStack {
                Text(item.title).lineLimit(1).font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                DownloadButton(item: item).labelStyle(.iconOnly).buttonStyle(.plain)
            }
            if let progress = downloads.progress[item.id] {
                ProgressView(value: progress).tint(Palette.ambar)
            } else if let error = downloads.errors[item.id] {
                Text(error).foregroundStyle(.red).lineLimit(2)
            }
        }
        .help(item.title)
        .contextMenu {
            Button("Destacar en Inicio") { chosen = item.id; tab = .home; closeSearch() }
            DownloadButton(item: item)
        }
    }
}

struct HomeActionStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .padding(.horizontal, primary ? 24 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(primary ? .black : .white)
            .background(primary ? .white : .white.opacity(0.16), in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.70 : 1)
    }
}

struct WatchProgress: View {
    let item: LinkItem
    var body: some View {
        if let duration = item.duration, duration > 0, item.resumePoint > 0 {
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.25))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Palette.xenon)
                            .frame(width: proxy.size.width * item.resumePoint / Double(duration))
                    }
            }
            .frame(height: 4)
        }
    }
}

struct FilmButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if hovering {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2)
                    Image(systemName: "play.circle.fill").font(.system(size: 36))
                        .symbolRenderingMode(.palette).foregroundStyle(.black, .white)
                }
            }
            .onHover { hovering = $0 }
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
    }
}

private struct VideoRail<Entry: Identifiable, Tile: View>: View {
    let title: String
    let entries: [Entry]
    let columns: Int
    @ViewBuilder let tile: (Entry) -> Tile
    @State private var first: Entry.ID?

    var body: some View {
        let index = entries.firstIndex(where: { $0.id == first }) ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(size: 21, weight: .bold))
                Spacer()
                if entries.count > columns {
                    Button("Anterior", systemImage: "chevron.left") {
                        first = entries[max(0, index - columns)].id
                    }
                    .disabled(index == 0)
                    Button("Siguiente", systemImage: "chevron.right") {
                        first = entries[min(entries.count - columns, index + columns)].id
                    }
                    .disabled(index >= entries.count - columns)
                }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain)
            .font(.system(size: 16, weight: .bold))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(entries) { entry in
                        tile(entry)
                            .containerRelativeFrame(.horizontal, count: columns, spacing: 16)
                            .id(entry.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $first, anchor: .leading)
            .scrollIndicators(.hidden)
        }
    }
}

private struct SceneStrip: View {
    struct Scene: Identifiable {
        let id: Int
    }
    let item: LinkItem
    let columns: Int
    let play: (Double) -> Void

    var body: some View {
        let duration = item.duration ?? 0
        let count = min(16, max(5, duration / 180))
        let scenes = (0..<count).map { Scene(id: duration * $0 / count) }
        VideoRail(title: "Explorar escenas", entries: scenes, columns: columns) { scene in
            Button { play(Double(scene.id)) } label: {
                Color(white: 0.09).aspectRatio(16/9, contentMode: .fit)
                    .overlay {
                        FrameImage(file: item.playableURL, seconds: Double(scene.id) + 1.5)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text(Format.duration(scene.id)).monospacedDigit()
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.76), in: .rect(cornerRadius: 5))
                            .padding(8)
                    }
                    .clipShape(.rect(cornerRadius: 10))
            }
            .buttonStyle(FilmButtonStyle())
            .help("Reproducir desde \(Format.duration(scene.id))")
        }
    }
}

/// Los fotogramas se generan bajo demanda, solo a partir de archivos locales.
struct FrameImage: View {
    let file: URL
    let seconds: Double
    @State private var frame: CGImage?

    var body: some View {
        GeometryReader { proxy in
            if let frame {
                Image(decorative: frame, scale: 1)
                    .resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    .offset(y: -max(0, proxy.size.width * CGFloat(frame.height) / CGFloat(frame.width) - proxy.size.height) * 0.26)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                Image(systemName: "film").font(.title2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: file) {
            guard file.isFileURL else { return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 900, height: 900)
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let result = try? await generator.image(at: time), !Task.isCancelled else { return }
            frame = result.image
        }
    }
}

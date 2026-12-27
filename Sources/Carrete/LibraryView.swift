import SwiftUI
import AppKit

struct LibraryView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadManager
    @AppStorage("sidebarHidden") private var hideFolders = false
    @AppStorage("compactLibrary") private var compact = false
    @AppStorage("librarySort") private var order = Order.recent
    let tab: HomeTab
    @Binding var shelf: Shelf
    let query: String
    let columns: Int
    let add: () -> Void
    let play: (LinkItem, Double?) -> Void

    private enum Order: String, CaseIterable {
        // Preserve the original stored values independently of the display language.
        case recent = "Más recientes", title = "Título", watched = "Última reproducción"

        var label: String {
            switch self {
            case .recent: return "Recently Added"
            case .title: return "Title"
            case .watched: return "Last Watched"
            }
        }
    }
    private enum Edit: Equatable {
        case newFolder, folder(UUID), title(UUID)
    }
    @State private var edit: Edit?
    @State private var draft = ""
    @FocusState private var focused: UUID?

    private var items: [LinkItem] {
        var list = library.links(in: tab == .library ? shelf : .all)
        if tab == .downloads {
            list = list.filter {
                $0.isDownloaded || downloads.progress[$0.id] != nil || downloads.errors[$0.id] != nil
            }
        }
        if !query.isEmpty {
            list = list.filter {
                $0.title.localizedStandardContains(query) || ($0.author ?? "").localizedStandardContains(query)
            }
        }
        switch order {
        case .recent: break
        case .title: list.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .watched: list.sort { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        }
        return list
    }

    var body: some View {
        let videos = items
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                Text(tab == .home ? "Search Results" : tab == .library ? "My Library" : "Downloads")
                    .font(.system(size: 30, weight: .bold)).tracking(-0.7)
                Text(Format.linkCount(videos.count))
                    .foregroundStyle(.white.opacity(0.70))
                Spacer()
                if tab == .library {
                    Button(hideFolders ? "Show Folders" : "Hide Folders", systemImage: "folder") {
                        hideFolders.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .help(hideFolders ? "Show Folders" : "Hide Folders")
                }
                Menu {
                    Picker("Sort By", selection: $order) {
                        ForEach(Order.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(order.label, systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Sort")
                HStack(spacing: 0) {
                    layoutButton(false, icon: "square.grid.2x2.fill", title: "Grid")
                    layoutButton(true, icon: "list.bullet", title: "List")
                }
                .padding(3).background(.white.opacity(0.09), in: Capsule())
            }
            .font(.system(size: 14, weight: .medium))
            .buttonStyle(.plain)
            if tab == .library && !hideFolders { folders }
            if videos.isEmpty {
                empty
            } else if compact {
                LazyVStack(spacing: 10) {
                    ForEach(videos) { row($0, large: false) }
                }
            } else if videos.count == 1, let item = videos.first {
                row(item, large: true)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: columns),
                          alignment: .leading, spacing: 28) {
                    ForEach(videos) { poster($0) }
                }
            }
        }
        .padding(.top, 20).padding(.bottom, 32)
        .alert(editTitle, isPresented: Binding(get: { edit != nil }, set: { if !$0 { edit = nil } })) {
            TextField("Name", text: $draft)
            Button("Save", action: commit).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) { edit = nil }
        }
        .onChange(of: hideFolders) { _, hidden in
            if hidden { shelf = .all }
        }
    }

    private func layoutButton(_ isList: Bool, icon: String, title: String) -> some View {
        Button { compact = isList } label: {
            Image(systemName: icon).frame(width: 36, height: 27)
                .background(.white.opacity(compact == isList ? 0.19 : 0), in: Capsule())
                .contentShape(Capsule())
        }.help(title).accessibilityLabel(title)
    }

    private var folders: some View {
        HStack(spacing: 16) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    filter(.all, icon: "square.stack")
                    filter(.unfiled, icon: "tray")
                        .dropDestination(for: String.self) { ids, _ in
                            library.move(ids.compactMap { UUID(uuidString: $0) }, to: nil)
                            return true
                        }
                    ForEach(library.folders) { folder in
                        filter(.folder(folder.id), icon: "folder")
                            .dropDestination(for: String.self) { ids, _ in
                                library.move(ids.compactMap { UUID(uuidString: $0) }, to: folder.id)
                                return true
                            }
                            .contextMenu {
                                Button("Rename Folder") { draft = folder.name; edit = .folder(folder.id) }
                                Button("Delete Folder", role: .destructive) {
                                    if shelf == .folder(folder.id) { shelf = .all }
                                    library.deleteFolder(folder.id)
                                }
                            }
                    }
                }
            }.scrollIndicators(.hidden)
            Button("New Folder", systemImage: "folder.badge.plus") {
                draft = ""
                edit = .newFolder
            }
            .fixedSize()
        }
        .font(.system(size: 14, weight: .medium)).buttonStyle(.plain)
    }

    private func filter(_ value: Shelf, icon: String) -> some View {
        Button { shelf = value } label: {
            Label(library.name(of: value), systemImage: icon)
                .padding(.horizontal, 15).frame(height: 34)
                .foregroundStyle(shelf == value ? .black : .white)
                .background(.white.opacity(shelf == value ? 1 : 0.11), in: Capsule())
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            if !query.isEmpty || tab == .home {
                Label("No Results", systemImage: "magnifyingglass")
            } else if tab == .downloads {
                Label("No Downloads Yet", systemImage: "arrow.down.circle")
            } else {
                Label(shelf == .all ? "No Saved Videos" : "This Folder Is Empty", systemImage: "folder")
            }
        } description: {
            if !query.isEmpty { Text("Try a different title or creator.") }
            else if tab == .downloads { Text("Click the download arrow to watch a video offline.") }
        } actions: {
            if tab == .library && query.isEmpty { Button("Add Link", action: add) }
        }
        .frame(maxWidth: .infinity, minHeight: 250)
    }

    private func row(_ item: LinkItem, large: Bool) -> some View {
        HStack(spacing: large ? 36 : 20) {
            artwork(item, portrait: large, showProgress: false)
                .frame(width: large ? CGFloat(columns == 4 ? 230 : 288) : 146)
            VStack(alignment: .leading, spacing: large ? 16 : 6) {
                Text(item.title)
                    .font(.system(size: large ? 32 : 16, weight: .bold))
                    .tracking(large ? -0.7 : 0)
                    .frame(maxWidth: large ? 520 : .infinity, alignment: .leading)
                    .lineLimit(large ? 3 : 1)
                    .onTapGesture(count: 2) { rename(item) }
                    .help("Double-click to edit the title")
                HStack(spacing: 14) {
                    if let author = item.author ?? item.url.host { Text(author).lineLimit(1) }
                    if let duration = item.duration { Text(Format.duration(duration)) }
                    if item.isDownloaded { Label("Downloaded", systemImage: "checkmark.circle.fill") }
                }.foregroundStyle(.white.opacity(0.70))
                if item.resumePoint > 0 {
                    HStack(spacing: 12) {
                        if item.duration != nil { WatchProgress(item: item).frame(maxWidth: large ? 220 : 120) }
                        Text("Resume at \(Format.duration(Int(item.resumePoint)))")
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.70))
                    }
                }
                state(item)
                if large {
                    HStack(spacing: 10) {
                        Button { play(item, nil) } label: {
                            Label(item.resumePoint > 0 ? "Resume" : "Play", systemImage: "play.fill")
                        }.buttonStyle(HomeActionStyle(primary: true))
                        DownloadButton(item: item).buttonStyle(HomeActionStyle()).labelStyle(.iconOnly)
                        options(item)
                    }.padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
            if !large {
                DownloadButton(item: item).buttonStyle(.plain).labelStyle(.iconOnly)
                options(item)
            }
        }
        .padding(large ? 24 : 12)
        .background(Color(white: 0.075), in: .rect(cornerRadius: 16))
        .contextMenu { actions(item) }
    }

    private func poster(_ item: LinkItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            artwork(item, portrait: true)
            HStack(spacing: 4) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                options(item)
            }
            HStack {
                Text(item.author ?? item.url.host ?? "").lineLimit(1)
                Spacer()
                if let duration = item.duration { Text(Format.duration(duration)) }
            }.foregroundStyle(.white.opacity(0.70))
            state(item)
        }
        .contextMenu { actions(item) }
    }

    private func artwork(_ item: LinkItem, portrait: Bool, showProgress: Bool = true) -> some View {
        Button { play(item, nil) } label: {
            Color(white: 0.1)
                .aspectRatio(portrait ? 0.75 : 16/9, contentMode: .fit)
                .overlay { Cover(item: item) }
                .overlay(alignment: .bottom) { if showProgress { WatchProgress(item: item) } }
                .clipShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(FilmButtonStyle())
        .accessibilityLabel("Play \(item.title)")
        .focused($focused, equals: item.id)
        .onDeleteCommand { if focused == item.id { remove(item) } }
        .draggable(item.id.uuidString)
    }

    @ViewBuilder private func state(_ item: LinkItem) -> some View {
        if let progress = downloads.progress[item.id] {
            ProgressView(value: progress).tint(Palette.ambar)
        } else if let error = downloads.errors[item.id] {
            Text(error).foregroundStyle(.red).lineLimit(2)
        }
    }

    private func options(_ item: LinkItem) -> some View {
        Menu { actions(item) } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold))
                .frame(width: 32, height: 28)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More options")
    }

    @ViewBuilder private func actions(_ item: LinkItem) -> some View {
        Button("Play from Beginning") { play(item, 0) }
        DownloadButton(item: item)
        Divider()
        Button("Edit Title…") { rename(item) }
        Menu("Move to") {
            Button("Unfiled") { library.move([item.id], to: nil) }
            ForEach(library.folders) { folder in
                Button(folder.name) { library.move([item.id], to: folder.id) }
            }
        }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
        }
        Button("Open in Browser") { NSWorkspace.shared.open(item.url) }
        Divider()
        Button("Remove from Carrete", role: .destructive) { remove(item) }
    }

    private func remove(_ item: LinkItem) {
        downloads.cancel(item.id)
        library.remove(item.id)
    }

    private func rename(_ item: LinkItem) {
        draft = item.title
        edit = .title(item.id)
    }

    private var editTitle: String {
        switch edit {
        case .newFolder: return "New Folder"
        case .folder: return "Rename Folder"
        case .title: return "Edit Title"
        case nil: return ""
        }
    }

    private func commit() {
        switch edit {
        case .newFolder:
            if let folder = library.addFolder(named: draft) { shelf = .folder(folder.id) }
        case .folder(let id): library.renameFolder(id, to: draft)
        case .title(let id): library.rename(id, to: draft)
        case nil: break
        }
        edit = nil
    }
}

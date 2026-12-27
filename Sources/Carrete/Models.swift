import Foundation

enum LinkKind: String, Codable {
    case dailymotion   // se reproduce en el player de Dailymotion
    case media         // archivo o stream directo (mp4, m3u8…), va a AVPlayer
    case web           // cualquier otra página
}

struct LinkItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var url: URL
    var kind: LinkKind
    var videoID: String? = nil
    var title: String
    var author: String? = nil
    var duration: Int? = nil
    var thumbnailURL: URL? = nil
    var folderID: UUID? = nil
    var addedAt: Date = Date()
    var localPath: String? = nil
    /// Segundo en que se dejó de ver, para retomar ahí.
    var position: Double? = nil
    var lastPlayedAt: Date? = nil

    var resumePoint: Double {
        guard let position, position > 5 else { return 0 }
        if let duration, position > Double(duration) - 20 { return 0 }
        return position
    }

    /// Archivo descargado si existe; si no, el link original.
    var playableURL: URL {
        if let localPath, FileManager.default.fileExists(atPath: localPath) {
            return URL(fileURLWithPath: localPath)
        }
        return url
    }

    var isDownloaded: Bool {
        guard let localPath else { return false }
        return FileManager.default.fileExists(atPath: localPath)
    }

    var isDownloadable: Bool {
        guard ["https", "http"].contains(url.scheme?.lowercased()) else { return false }
        switch kind {
        case .dailymotion: return videoID?.isEmpty == false
        case .media: return url.pathExtension.lowercased() != "m3u8"
        case .web: return false
        }
    }
}

struct Folder: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
}

enum Shelf: Hashable {
    case all
    case unfiled
    case folder(UUID)
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var folders: [Folder] = []
    @Published private(set) var links: [LinkItem] = []

    private struct Snapshot: Codable {
        var folders: [Folder]
        var links: [LinkItem]
    }

    private let fileURL: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Carrete", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("library.json")
        load()
    }

    // MARK: Lectura

    func links(in shelf: Shelf) -> [LinkItem] {
        let subset: [LinkItem]
        switch shelf {
        case .all:
            subset = links
        case .unfiled:
            subset = links.filter { $0.folderID == nil }
        case .folder(let id):
            subset = links.filter { $0.folderID == id }
        }
        return subset.sorted { $0.addedAt > $1.addedAt }
    }

    func count(in shelf: Shelf) -> Int {
        switch shelf {
        case .all:
            return links.count
        case .unfiled:
            return links.filter { $0.folderID == nil }.count
        case .folder(let id):
            return links.filter { $0.folderID == id }.count
        }
    }

    func name(of shelf: Shelf) -> String {
        switch shelf {
        case .all:
            return "Todos"
        case .unfiled:
            return "Sin carpeta"
        case .folder(let id):
            return folders.first(where: { $0.id == id })?.name ?? "Carpeta"
        }
    }

    func link(id: UUID?) -> LinkItem? {
        guard let id else { return nil }
        return links.first(where: { $0.id == id })
    }

    // MARK: Carpetas

    @discardableResult
    func addFolder(named name: String) -> Folder? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folder = Folder(name: trimmed)
        folders.append(folder)
        save()
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = trimmed
        save()
    }

    /// Elimina la carpeta; sus links quedan en "Sin carpeta".
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for index in links.indices where links[index].folderID == id {
            links[index].folderID = nil
        }
        save()
    }

    // MARK: Links

    func add(url: URL, folderID: UUID?) -> UUID {
        let item = LinkResolver.makeItem(url: url, folderID: folderID)
        add(item)

        if item.kind == .dailymotion, let videoID = item.videoID {
            let itemID = item.id
            Task {
                guard let meta = await LinkResolver.fetchDailymotionMeta(id: videoID) else { return }
                self.update(itemID) { stored in
                    if stored.title == item.title, let title = meta.title, !title.isEmpty { stored.title = title }
                    stored.author = meta.owner
                    stored.duration = meta.duration
                    stored.thumbnailURL = meta.thumbnail.flatMap { URL(string: $0) }
                }
            }
        }
        return item.id
    }

    func add(_ item: LinkItem) {
        links.append(item)
        save()
    }

    func remove(_ id: UUID) {
        links.removeAll { $0.id == id }
        save()
    }

    func move(_ ids: [UUID], to folderID: UUID?) {
        for index in links.indices where ids.contains(links[index].id) {
            links[index].folderID = folderID
        }
        save()
    }

    func update(_ id: UUID, _ change: (inout LinkItem) -> Void) {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return }
        change(&links[index])
        save()
    }

    /// Guarda dónde quedó la reproducción.
    func setPosition(_ id: UUID, _ seconds: Double) {
        guard let index = links.firstIndex(where: { $0.id == id }) else { return }
        links[index].position = seconds > 0 ? seconds : nil
        links[index].lastPlayedAt = Date()
        save()
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id) { $0.title = trimmed }
    }

    // MARK: Disco

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(Snapshot.self, from: data) else { return }
        folders = snapshot.folders
        links = snapshot.links
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(Snapshot(folders: folders, links: links)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

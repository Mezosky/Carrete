import Foundation

struct DownloadError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw DownloadError("El servidor respondió \(http.statusCode).")
        }
        if ["text/html", "application/json"].contains(response.mimeType) {
            throw DownloadError("El enlace no devolvió un archivo multimedia.")
        }
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var progress: [UUID: Double] = [:]
    @Published private(set) var errors: [UUID: String] = [:]

    private struct Job {
        let task: Task<Void, Never>
        let observer: FileProgress
    }
    private var tasks: [UUID: Job] = [:]
    private let folder: URL
    private let session: URLSession

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    init(folder: URL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Carrete", isDirectory: true), session: URLSession? = nil) {
        self.folder = folder
        self.session = session ?? Self.makeSession()
    }

    func start(_ item: LinkItem, library: Library) {
        let id = item.id
        guard item.isDownloadable, !item.isDownloaded, tasks[id] == nil else { return }
        errors[id] = nil
        progress[id] = 0

        let observer = FileProgress { [weak self] fraction in
            self?.progress[id] = fraction
        }
        let task = Task {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer {
                try? FileManager.default.removeItem(at: temporary)
                // Un reintento puede haber empezado mientras se cancelaba esta tarea.
                if !Task.isCancelled { clear(id) }
            }
            do {
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
                let file: URL
                let name: String
                if item.kind == .dailymotion, let videoID = item.videoID {
                    file = try await DailymotionDownload.fetch(
                        id: videoID, in: temporary, session: session, delegate: observer
                    ) { observer.report?($0) }
                    name = item.title + ".mp4"
                } else {
                    file = temporary.appendingPathComponent("archivo")
                    let (url, response) = try await session.download(from: item.url, delegate: observer)
                    defer { try? FileManager.default.removeItem(at: url) }
                    try DownloadError.check(response)
                    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
                        throw DownloadError("El archivo está vacío.")
                    }
                    try FileManager.default.moveItem(at: url, to: file)
                    name = item.url.lastPathComponent
                }

                try Task.checkCancellation()
                guard library.link(id: id) != nil else { return }
                let destination = try store(file, as: name)
                library.update(id) { $0.localPath = destination.path }
            } catch {
                if !Task.isCancelled { errors[id] = error.localizedDescription }
            }
        }
        tasks[id] = Job(task: task, observer: observer)
    }

    func cancel(_ id: UUID) {
        tasks[id]?.task.cancel()
        clear(id)
    }

    private func clear(_ id: UUID) {
        tasks[id]?.observer.report = nil
        tasks[id] = nil
        progress[id] = nil
    }

    private func store(_ file: URL, as name: String) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let safeName = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
            .joined(separator: "-")
        var base = (safeName as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        while base.utf8.count > 220 { base.removeLast() }
        if base.isEmpty { base = "Video" }
        let ext = (safeName as NSString).pathExtension
        var destination = folder.appendingPathComponent(base).appendingPathExtension(ext)
        var copy = 2
        while manager.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(base) \(copy)").appendingPathExtension(ext)
            copy += 1
        }
        try manager.moveItem(at: file, to: destination)
        return destination
    }
}

private final class FileProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    @MainActor var report: ((Double) -> Void)?
    @MainActor private var observation: NSKeyValueObservation?

    @MainActor init(report: @escaping (Double) -> Void) {
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        Task { @MainActor [self] in
            self.observation = task.progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self] value, _ in
                let fraction = value.fractionCompleted
                Task { @MainActor in self?.report?(fraction) }
            }
        }
    }
}

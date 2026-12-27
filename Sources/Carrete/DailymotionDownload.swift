import AVFoundation
import Foundation

/// Los enlaces de reproducción caducan. Se solicitan al empezar cada descarga.
enum DailymotionDownload {
    private struct Metadata: Decodable {
        struct Source: Decodable {
            let type: String
            let url: String
        }
        let mode: String?
        let qualities: [String: [Source]]?
    }

    private static let unsupported = DownloadError("Dailymotion does not offer a compatible version of this video.")

    static func fetch(id: String, in directory: URL, session: URLSession, delegate: URLSessionTaskDelegate? = nil,
                      progress: @MainActor (Double) -> Void) async throws -> URL {
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber }),
              let metadataURL = URL(string: "https://www.dailymotion.com/player/metadata/video/\(id)")
        else { throw unsupported }
        let (data, response) = try await session.data(from: metadataURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let metadata = try? JSONDecoder().decode(Metadata.self, from: data),
              metadata.mode == "vod", let qualities = metadata.qualities else { throw unsupported }

        let output = directory.appendingPathComponent("video.mp4")
        let sources = qualities.sorted { (Int($0.key) ?? 0) > (Int($1.key) ?? 0) }.flatMap(\.value)
        if let source = sources.first(where: { $0.type == "video/mp4" }) {
            let url = try trustedURL(source.url)
            let (file, response) = try await session.download(from: url, delegate: delegate)
            defer { try? FileManager.default.removeItem(at: file) }
            try DownloadError.check(response)
            try FileManager.default.moveItem(at: file, to: output)
        } else {
            guard let source = sources.first(where: { $0.type.lowercased().contains("mpegurl") })
            else { throw unsupported }
            let master = try await playlist(trustedURL(source.url), session: session)
            let media: Playlist
            if let variant = try master.bestVariant() {
                media = try await playlist(variant, session: session)
            } else {
                media = master
            }
            let parts = try media.segments()
            let input = directory.appendingPathComponent(media.hasMap ? "partes.mp4" : "partes.ts")
            try await assemble(parts, into: input, session: session, progress: progress)
            try Task.checkCancellation()
            try await export(input, to: output)
        }
        let asset = AVURLAsset(url: output)
        guard try await asset.load(.isPlayable), try await !asset.loadTracks(withMediaType: .video).isEmpty
        else { throw unsupported }
        return output
    }

    private static func trustedURL(_ text: String, relativeTo base: URL? = nil) throws -> URL {
        guard let url = URL(string: text, relativeTo: base)?.absoluteURL,
              url.scheme == "https", let host = url.host?.lowercased(),
              ["dailymotion.com", "dmcdn.net"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { throw unsupported }
        return url
    }

    private static func playlist(_ url: URL, session: URLSession) async throws -> Playlist {
        let (data, response) = try await session.data(from: url)
        try DownloadError.check(response)
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.first == "#EXTM3U" else { throw unsupported }
        return Playlist(lines: lines, base: response.url ?? url)
    }

    struct Playlist {
        let lines: [Substring]
        let base: URL
        var hasMap: Bool { lines.contains { $0.hasPrefix("#EXT-X-MAP:") } }

        func bestVariant() throws -> URL? {
            var best: (bandwidth: Int, url: URL)?
            for (line, path) in zip(lines, lines.dropFirst()) where line.hasPrefix("#EXT-X-STREAM-INF:") {
                guard !path.hasPrefix("#"), !line.contains("AUDIO="),
                      let value = line.firstMatch(of: #/(?:^|[:,])BANDWIDTH=(\d+)/#),
                      let bandwidth = Int(value.1), bandwidth > (best?.bandwidth ?? 0)
                else { continue }
                best = (bandwidth, try trustedURL(String(path), relativeTo: base))
            }
            return best?.url
        }

        func segments() throws -> [URL] {
            guard lines.contains("#EXT-X-ENDLIST"), lines.contains(where: { $0.hasPrefix("#EXTINF:") })
            else { throw unsupported }
            var parts: [URL] = []
            for line in lines {
                if line.hasPrefix("#EXT-X-KEY:") || line.hasPrefix("#EXT-X-SESSION-KEY:") {
                    throw DownloadError("This video is protected.")
                }
                if line.hasPrefix("#EXT-X-BYTERANGE:") || line == "#EXT-X-DISCONTINUITY" {
                    throw unsupported
                }
                if line.hasPrefix("#EXT-X-MAP:") {
                    guard parts.isEmpty, !line.contains("BYTERANGE="),
                          let match = line.firstMatch(of: #/URI="([^"]+)"/#) else { throw unsupported }
                    parts.append(try trustedURL(String(match.1), relativeTo: base))
                } else if !line.hasPrefix("#") {
                    parts.append(try trustedURL(String(line), relativeTo: base))
                }
            }
            guard parts.count > (hasMap ? 1 : 0) else { throw unsupported }
            return parts
        }
    }

    // Lotes pequeños para limitar la memoria incluso en películas largas.
    private static func assemble(_ parts: [URL], into file: URL, session: URLSession,
                                 progress: @MainActor (Double) -> Void) async throws {
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        let batch = 6
        for start in stride(from: 0, to: parts.count, by: batch) {
            try Task.checkCancellation()
            let end = min(start + batch, parts.count)
            try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                for index in start..<end {
                    group.addTask {
                        (index, try await segment(parts[index], session: session))
                    }
                }
                var buffer = Array(repeating: Data(), count: end - start)
                for try await (index, bytes) in group { buffer[index - start] = bytes }
                for bytes in buffer { try handle.write(contentsOf: bytes) }
            }
            await progress(Double(end) / Double(parts.count) * 0.99)
        }
    }

    private static func segment(_ url: URL, session: URLSession) async throws -> Data {
        for attempt in 0...2 {
            do {
                let (data, response) = try await session.data(from: url)
                try DownloadError.check(response)
                guard !data.isEmpty else { throw DownloadError("The server returned an empty video segment.") }
                return data
            } catch {
                try Task.checkCancellation()
                guard attempt < 2 else { throw error }
                try await Task.sleep(for: .seconds(attempt + 1))
            }
        }
        throw unsupported
    }

    private static func export(_ input: URL, to output: URL) async throws {
        let asset = AVURLAsset(url: input)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
              exporter.supportedFileTypes.contains(.mp4) else { throw unsupported }
        if #available(macOS 15, *) {
            try await exporter.export(to: output, as: .mp4)
        } else {
            exporter.outputURL = output
            exporter.outputFileType = .mp4
            await withTaskCancellationHandler {
                await exporter.export()
            } onCancel: {
                exporter.cancelExport()
            }
            guard exporter.status == .completed else { throw exporter.error ?? unsupported }
        }
    }
}

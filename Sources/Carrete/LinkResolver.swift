import Foundation

enum LinkResolver {
    /// ID del player del sitio de Dailymotion. Si deja de responder, WebPlayer
    /// carga la página normal del video como respaldo.
    static let dailymotionPlayerID = "xtv3w"

    private static let mediaExtensions: Set<String> = ["mp4", "m4v", "mov", "m3u8", "mp3", "m4a"]

    /// Convierte lo que el usuario pegó en una URL http(s) válida.
    static func normalize(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text),
              let host = url.host, host.contains(".") else { return nil }
        return url
    }

    static func dailymotionID(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }

        if host == "dai.ly" {
            return parts.first.flatMap(cleanID)
        }
        guard host == "dailymotion.com" || host.hasSuffix(".dailymotion.com") else { return nil }

        if let index = parts.firstIndex(of: "video"), parts.count > index + 1 {
            return cleanID(parts[index + 1])
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        if let value = query?.first(where: { $0.name == "video" })?.value {
            return cleanID(value)
        }
        return nil
    }

    /// Los links antiguos traen "x2abc_titulo-del-video"; el ID es lo que va antes del guion bajo.
    private static func cleanID(_ raw: String) -> String? {
        let head = raw.split(separator: "_").first.map(String.init) ?? raw
        let id = head.filter { $0.isLetter || $0.isNumber }
        return id.isEmpty ? nil : id
    }

    static func makeItem(url: URL, folderID: UUID?) -> LinkItem {
        if let id = dailymotionID(from: url) {
            return LinkItem(url: url, kind: .dailymotion, videoID: id,
                            title: "Video de Dailymotion", folderID: folderID)
        }
        if mediaExtensions.contains(url.pathExtension.lowercased()) {
            let name = url.deletingPathExtension().lastPathComponent
            let title = (name.removingPercentEncoding ?? name)
                .replacingOccurrences(of: "_", with: " ")
            return LinkItem(url: url, kind: .media,
                            title: title.isEmpty ? (url.host ?? "Video") : title,
                            author: url.host, folderID: folderID)
        }
        let path = url.path == "/" ? "" : url.path
        return LinkItem(url: url, kind: .web,
                        title: (url.host ?? "Página") + path,
                        author: url.host, folderID: folderID)
    }

    static func playerURL(forVideoID id: String, startTime: Double = 0) -> URL {
        var text = "https://geo.dailymotion.com/player/\(dailymotionPlayerID).html?video=\(id)"
        if startTime > 0 {
            text += "&startTime=\(Int(startTime))"
        }
        return URL(string: text)!
    }

    // MARK: Metadatos (API pública de Dailymotion)

    struct DailymotionMeta: Decodable {
        let title: String?
        let duration: Int?
        let thumbnail: String?
        let owner: String?

        enum CodingKeys: String, CodingKey {
            case title
            case duration
            case thumbnail = "thumbnail_480_url"
            case owner = "owner.screenname"
        }
    }

    static func fetchDailymotionMeta(id: String) async -> DailymotionMeta? {
        guard var components = URLComponents(string: "https://api.dailymotion.com/video/\(id)") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "fields", value: "title,duration,thumbnail_480_url,owner.screenname")
        ]
        guard let url = components.url else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            return try JSONDecoder().decode(DailymotionMeta.self, from: data)
        } catch {
            return nil
        }
    }
}

enum Format {
    /// 4949 -> "1:22:29"
    static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func linkCount(_ count: Int) -> String {
        switch count {
        case 0: return "Sin enlaces"
        case 1: return "1 enlace"
        default: return "\(count) enlaces"
        }
    }
}

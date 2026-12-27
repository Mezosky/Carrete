import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

struct Cover: View {
    let item: LinkItem
    @Environment(\.displayScale) private var displayScale
    @State private var artwork: CGImage?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let target = min(2560, max(512, Int(ceil(w * displayScale / 256)) * 256))
            ZStack {
                if let artwork {
                    let scale = max(w / CGFloat(artwork.width), h / CGFloat(artwork.height))
                    let height = CGFloat(artwork.height) * scale
                    Image(decorative: artwork, scale: 1)
                        .resizable().interpolation(.high)
                        .frame(width: CGFloat(artwork.width) * scale, height: height)
                        .offset(y: (h - height) * (height > w ? 0.24 : 0.5))
                        .frame(width: w, height: h, alignment: .top)
                        .clipped()
                } else if item.isDownloaded {
                    FrameImage(file: item.playableURL, seconds: max(1, item.resumePoint))
                } else {
                    Image(systemName: item.kind == .web ? "globe" : "film.stack")
                        .font(.system(size: min(112, h * 0.32)))
                        .foregroundStyle(.white.opacity(0.25))
                        .frame(width: w, height: h)
                        .background(Color(white: 0.09))
                }
            }
            .task(id: "\(item.id)-\(item.thumbnailURL?.absoluteString ?? "")-\(target)") {
                guard let image = await CoverStore.shared.image(for: item, width: target),
                      !Task.isCancelled else { return }
                artwork = image
            }
        }
    }
}

/// El archivo de caché conserva el original. Las ampliaciones viven solo en memoria.
actor CoverStore {
    static let shared = CoverStore()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let images = NSCache<NSString, CGImage>()
    private let folder = URL.cachesDirectory.appending(path: "Carrete/Portadas")

    init() {
        images.totalCostLimit = 72 * 1024 * 1024
    }

    func image(for item: LinkItem, width: Int) async -> CGImage? {
        guard let thumb = item.thumbnailURL else { return nil }
        let key = "\(item.id)-\(width)" as NSString
        if let hit = images.object(forKey: key) { return hit }
        let file = folder.appendingPathComponent(item.id.uuidString)
        var original = Self.decode(try? Data(contentsOf: file))
        if original == nil, let id = item.videoID,
           let url = URL(string: "https://api.dailymotion.com/video/\(id)?fields=thumbnail_1080_url"),
           let (bytes, _) = try? await URLSession.shared.data(from: url),
           let meta = try? JSONDecoder().decode([String: String].self, from: bytes),
           let path = meta["thumbnail_1080_url"], let full = URL(string: path),
           let (data, _) = try? await URLSession.shared.data(from: full),
           let decoded = Self.decode(data) {
            original = decoded
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        if original == nil, !Task.isCancelled {
            original = Self.decode(try? await URLSession.shared.data(from: thumb).0)
        }
        guard let original, !Task.isCancelled else { return nil }
        let result = enhanced(original, width: width)
        images.setObject(result, forKey: key, cost: result.bytesPerRow * result.height)
        return result
    }

    private static func decode(_ data: Data?) -> CGImage? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func enhanced(_ image: CGImage, width: Int) -> CGImage {
        guard width > image.width else { return image }
        let source = CIImage(cgImage: image)
        let resize = CIFilter.lanczosScaleTransform()
        resize.inputImage = source
        resize.scale = min(3, Float(width) / Float(image.width))
        resize.aspectRatio = 1
        guard let scaled = resize.outputImage else { return image }
        let sharpening = CIFilter.unsharpMask()
        sharpening.inputImage = scaled.clampedToExtent()
        sharpening.radius = 1.4
        sharpening.intensity = 0.38
        return context.createCGImage(sharpening.outputImage ?? scaled, from: scaled.extent.integral) ?? image
    }
}

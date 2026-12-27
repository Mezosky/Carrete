import SwiftUI
import AppKit

/// Compilar junto con CarreteMark.swift y pasar una ruta .iconset como argumento.
@main
struct MakeIcon {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let base = RoundedRectangle(cornerRadius: 188, style: .continuous)
                let graphic = ZStack {
                    base.fill(LinearGradient(colors: [
                        Color(red: 0.10, green: 0.23, blue: 0.26),
                        Color(red: 0.035, green: 0.085, blue: 0.11),
                        Color(red: 0.008, green: 0.019, blue: 0.036)
                    ], startPoint: .top, endPoint: .bottom))
                    .overlay(base.strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.04)],
                                                             startPoint: .top, endPoint: .bottom), lineWidth: 5))
                    .frame(width: 824, height: 824)
                    .shadow(color: .black.opacity(0.33), radius: 18, y: 14)
                    CarreteMark(icon: true, small: size * scale < 32)
                        .frame(width: 654, height: 654)
                        .shadow(color: .black.opacity(0.55), radius: 11, y: 12)
                }.frame(width: 1024, height: 1024)
                let renderer = ImageRenderer(content: graphic)
                renderer.scale = CGFloat(size * scale) / 1024
                guard let cg = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let suffix = scale == 2 ? "@2x" : ""
                try png.write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}

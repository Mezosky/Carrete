import SwiftUI

/// La C de Carrete es una bobina abierta. El Dock y la barra comparten el mismo trazado.
struct CarreteMark: View {
    var icon = false
    var small = false

    var body: some View {
        ZStack {
            let reel = Reel(small: small)
            if icon {
                reel.fill(LinearGradient(colors: [
                    Color(red: 0.72, green: 1, blue: 0.96),
                    Color(red: 0.19, green: 0.89, blue: 0.89),
                    Color(red: 0.005, green: 0.56, blue: 0.78)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), style: .init(eoFill: true))
                reel.stroke(.white.opacity(0.26), lineWidth: 2)
            } else {
                reel.fill(Color(red: 0.29, green: 0.85, blue: 0.88), style: .init(eoFill: true))
            }
            Play().fill(.white)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private struct Reel: Shape {
        let small: Bool
        func path(in rect: CGRect) -> Path {
            var arc = Path()
            arc.addArc(center: CGPoint(x: 53, y: 50), radius: 35,
                       startAngle: .degrees(43), endAngle: .degrees(317), clockwise: false)
            var reel = arc.strokedPath(.init(lineWidth: 24, lineCap: .round))
            if !small {
                for degrees in [55, 117.5, 180, 242.5, 305] {
                    let radians = degrees * Double.pi / 180
                    let x = 53 + cos(radians) * 35
                    let y = 50 + sin(radians) * 35
                    reel.addEllipse(in: CGRect(x: x - 6, y: y - 6, width: 12, height: 12))
                }
            }
            return reel.applying(CGAffineTransform(scaleX: rect.width / 100, y: rect.height / 100))
        }
    }

    private struct Play: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 45, y: 35))
            p.addQuadCurve(to: CGPoint(x: 51, y: 32), control: CGPoint(x: 45, y: 29))
            p.addLine(to: CGPoint(x: 77, y: 46.5))
            p.addQuadCurve(to: CGPoint(x: 77, y: 53.5), control: CGPoint(x: 83, y: 50))
            p.addLine(to: CGPoint(x: 51, y: 68))
            p.addQuadCurve(to: CGPoint(x: 45, y: 65), control: CGPoint(x: 45, y: 71))
            p.closeSubpath()
            return p.applying(CGAffineTransform(scaleX: rect.width / 100, y: rect.height / 100))
        }
    }
}

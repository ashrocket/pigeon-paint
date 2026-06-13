import AppKit
import CoreGraphics

// MARK: - PNG export (headless — no SwiftUI)

func renderToPNG(strokes: [Stroke], size: Int) -> Data {
    let s = size
    let scale = 2  // 2× for retina clarity
    let w = s * scale, h = s * scale

    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8,
        bytesPerRow: 0, space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

    // White background
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))

    // Flip Y so (0,0) is top-left like the canvas
    ctx.translateBy(x: 0, y: CGFloat(s))
    ctx.scaleBy(x: 1, y: -1)

    for stroke in strokes {
        let pts = stroke.points.map {
            CGPoint(x: $0.x * Double(s), y: $0.y * Double(s))
        }
        guard !pts.isEmpty else { continue }
        let lw = stroke.mode == .thick ? THICK_PX : THIN_PX
        let color = stroke.color.nsColor.cgColor

        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(lw)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if pts.count == 1 {
            let r = lw / 2
            ctx.fillEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r,
                                        width: lw, height: lw))
        } else {
            ctx.move(to: pts[0])
            for pt in pts.dropFirst() { ctx.addLine(to: pt) }
            ctx.strokePath()
        }
    }

    let img = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: img)
    return rep.representation(using: .png, properties: [:])!
}

// MARK: - Selftest stroke set

func makeSelfTestStrokes() -> [Stroke] {
    var out: [Stroke] = []

    // Pencil scribble
    let wave = (0...40).map { i -> (x: Double, y: Double) in
        let t = Double(i) / 40
        return (x: 0.05 + t * 0.4, y: 0.1 + sin(t * .pi * 3) * 0.06)
    }
    out.append(Stroke(color: .black, mode: .thick, points: wave))

    // Filled rectangle
    let rx0: CGFloat = 50, ry0: CGFloat = 200, rx1: CGFloat = 200, ry1: CGFloat = 320
    let corners = [CGPoint(x: rx0, y: ry0), CGPoint(x: rx1, y: ry0),
                   CGPoint(x: rx1, y: ry1), CGPoint(x: rx0, y: ry1), CGPoint(x: rx0, y: ry0)]
    out.append(Stroke(color: .blue, mode: .thick, points: corners.map { normalize($0) }))
    for line in scribbleFillRect(x0: rx0, y0: ry0, x1: rx1, y1: ry1, spacing: THIN_PX) {
        out.append(Stroke(color: .blue, mode: .thin, points: line.map { normalize($0) }))
    }

    // Filled ellipse
    let ex0: CGFloat = 260, ey0: CGFloat = 60, ex1: CGFloat = 460, ey1: CGFloat = 200
    out.append(Stroke(color: .red, mode: .thick,
                      points: ellipsePoints(x0: ex0, y0: ey0, x1: ex1, y1: ey1).map { normalize($0) }))
    for line in scribbleFillEllipse(x0: ex0, y0: ey0, x1: ex1, y1: ey1, spacing: THIN_PX) {
        out.append(Stroke(color: .red, mode: .thin, points: line.map { normalize($0) }))
    }

    // Diagonal line (green)
    out.append(Stroke(color: .green, mode: .thin,
                      points: [normalize(CGPoint(x: 300, y: 250)),
                               normalize(CGPoint(x: 500, y: 450))]))

    // Yellow dot
    out.append(Stroke(color: .yellow, mode: .thick,
                      points: [normalize(CGPoint(x: 80, y: 420))]))

    return out
}

// MARK: - CLI selftest runner

func runSelftest() {
    let strokes = makeSelfTestStrokes()
    let png = renderToPNG(strokes: strokes, size: CANVAS_SIZE)
    let url = URL(fileURLWithPath: "selftest.png")
    do {
        try png.write(to: url)
        print("selftest.png written — \(strokes.count) strokes")
    } catch {
        fputs("selftest failed: \(error)\n", stderr)
        exit(1)
    }
}

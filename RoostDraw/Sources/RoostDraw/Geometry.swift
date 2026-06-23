import CoreGraphics

// Canvas logical size — matches Python CANVAS_SIZE = 530
let CANVAS_SIZE: Int = 530
let CANVAS_F: CGFloat = 530

// Stroke widths in logical pixels
let THICK_PX: CGFloat = 14
let THIN_PX:  CGFloat = 5

// MARK: - Drawing tool enum (used by AppState + Geometry)

enum DrawingTool: String, CaseIterable, Sendable {
    case pencil, line, rect, ellipse, eraser

    var displayName: String { rawValue.capitalized }
    var shortcutKey: String {
        switch self {
        case .pencil: "P"; case .line: "L"; case .rect: "R"
        case .ellipse: "O"; case .eraser: "E"
        }
    }
    var symbolName: String {
        switch self {
        case .pencil:  "pencil"
        case .line:    "line.diagonal"
        case .rect:    "rectangle"
        case .ellipse: "oval"
        case .eraser:  "eraser"
        }
    }
}

// MARK: - Pure geometry (no AppKit / UI imports)

/// Dense horizontal lines filling a rectangle — replay-safe fill.
func scribbleFillRect(
    x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat,
    spacing: CGFloat
) -> [[CGPoint]] {
    let lx = min(x0, x1), rx = max(x0, x1)
    let ty = min(y0, y1), by = max(y0, y1)
    var lines: [[CGPoint]] = []
    var y = ty + spacing * 0.5
    while y < by {
        lines.append([CGPoint(x: lx, y: y), CGPoint(x: rx, y: y)])
        y += spacing
    }
    return lines
}

/// Dense horizontal chords filling an ellipse — replay-safe fill.
func scribbleFillEllipse(
    x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat,
    spacing: CGFloat
) -> [[CGPoint]] {
    let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
    let rx = abs(x1 - x0) / 2, ry = abs(y1 - y0) / 2
    guard rx >= 1, ry >= 1 else { return [] }
    var lines: [[CGPoint]] = []
    var y = cy - ry + spacing * 0.5
    while y < cy + ry {
        let dy = y - cy
        let norm = 1 - (dy / ry) * (dy / ry)
        if norm > 0 {
            let dx = rx * sqrt(norm)
            lines.append([CGPoint(x: cx - dx, y: y), CGPoint(x: cx + dx, y: y)])
        }
        y += spacing
    }
    return lines
}

/// Polygon approximating an ellipse (closed, n+1 points).
func ellipsePoints(
    x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat,
    segments: Int = 36
) -> [CGPoint] {
    let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
    let rx = abs(x1 - x0) / 2, ry = abs(y1 - y0) / 2
    return (0...segments).map { i in
        let a = 2 * CGFloat.pi * CGFloat(i) / CGFloat(segments)
        return CGPoint(x: cx + rx * cos(a), y: cy + ry * sin(a))
    }
}

/// Shift-key constraint: square/circle for shapes; 45° snap for line.
func applyConstraint(start: CGPoint, end: CGPoint, tool: DrawingTool) -> CGPoint {
    let dx = end.x - start.x, dy = end.y - start.y
    switch tool {
    case .line:
        let angle  = atan2(dy, dx)
        let snap   = round(angle / (CGFloat.pi / 4)) * (CGFloat.pi / 4)
        let dist   = hypot(dx, dy)
        return CGPoint(x: start.x + dist * cos(snap),
                       y: start.y + dist * sin(snap))
    case .rect, .ellipse:
        let side = min(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side),
                       y: start.y + (dy < 0 ? -side : side))
    default:
        return end
    }
}

/// Canvas-space point (0…CANVAS_F) → normalized 0…1 tuple.
func normalize(_ pt: CGPoint) -> (x: Double, y: Double) {
    (x: Double(pt.x / CANVAS_F), y: Double(pt.y / CANVAS_F))
}

// MARK: - Etch pen helpers (mirror the web tool's normalized math)

enum EtchDirection { case up, down, left, right }

/// Clamp a normalized coordinate to 0…1.
func clamp01(_ x: Double) -> Double { max(0, min(1, x)) }

/// Round a normalized coordinate to 4 decimals (matches the .rpaint.json writer).
func round4(_ x: Double) -> Double { (x * 10000).rounded() / 10000 }

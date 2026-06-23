import Foundation
import AppKit

// MARK: - Palette

enum PaintColor: String, CaseIterable, Sendable {
    case black, white, red, blue, green, yellow

    var hex: String {
        switch self {
        case .black:  "#111111"
        case .white:  "#ffffff"
        case .red:    "#d2413c"
        case .blue:   "#4583d6"
        case .green:  "#5d9e58"
        case .yellow: "#e7b63c"
        }
    }

    var nsColor: NSColor { NSColor(hexRGB: hex)! }

    var displayName: String { rawValue.capitalized }
}

// MARK: - Stroke

struct Stroke: Identifiable, Sendable {
    let id: UUID
    var color: PaintColor
    var mode: Mode
    var points: [(x: Double, y: Double)]  // normalized 0…1

    enum Mode: String, Sendable { case thick, thin }

    init(color: PaintColor, mode: Mode, points: [(x: Double, y: Double)]) {
        id = UUID()
        self.color = color
        self.mode = mode
        self.points = points
    }
}

// MARK: - JSON I/O  (.rpaint.json format)

enum RPaintError: Error {
    case malformed
}

func loadStrokes(from url: URL) throws -> [Stroke] {
    let data = try Data(contentsOf: url)
    guard
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let rawList = root["strokes"] as? [[Any]]
    else { throw RPaintError.malformed }

    return try rawList.map { raw in
        guard
            raw.count >= 3,
            let colorStr = raw[0] as? String,
            let modeStr  = raw[1] as? String,
            let rawPts   = raw[2] as? [[Double]]
        else { throw RPaintError.malformed }
        return Stroke(
            color:  PaintColor(rawValue: colorStr) ?? .black,
            mode:   Stroke.Mode(rawValue: modeStr) ?? .thick,
            points: rawPts.compactMap { pt in
                guard pt.count >= 2 else { return nil }
                return (x: pt[0], y: pt[1])
            }
        )
    }
}

func saveStrokes(_ strokes: [Stroke], title: String = "", to url: URL) throws {
    let raw: [[Any]] = strokes.map { s in
        [s.color.rawValue, s.mode.rawValue, s.points.map { [$0.x, $0.y] }]
    }
    var root: [String: Any] = ["version": 1, "strokes": raw]
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty { root["title"] = trimmed }   // additive; sim.py loaders only require `strokes`
    let data = try JSONSerialization.data(
        withJSONObject: root,
        options: [.prettyPrinted, .sortedKeys]
    )
    try data.write(to: url)
}

/// Read just the `title` field (if any) from a .rpaint.json file.
func loadTitle(from url: URL) -> String? {
    guard
        let data = try? Data(contentsOf: url),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    if let t = root["title"] as? String { return t }
    if let d = root["drawing"] as? [String: Any], let t = d["title"] as? String { return t }
    return nil
}

// MARK: - NSColor hex helper

extension NSColor {
    convenience init?(hexRGB: String) {
        let s = hexRGB.hasPrefix("#") ? String(hexRGB.dropFirst()) : hexRGB
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(
            srgbRed:   CGFloat((v >> 16) & 0xFF) / 255,
            green:     CGFloat((v >> 8)  & 0xFF) / 255,
            blue:      CGFloat( v        & 0xFF) / 255,
            alpha:     1
        )
    }
}

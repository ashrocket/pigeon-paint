import SwiftUI
import AppKit
import CoreImage
import UniformTypeIdentifiers

@MainActor
final class AppState: ObservableObject {

    // MARK: - Saved drawing

    @Published var strokes: [Stroke] = []
    private var undoGroups: [Int] = []          // stroke-count per logical action
    private var redoStack: [[Stroke]] = []       // each entry = one undone group

    // MARK: - Tool state

    @Published var tool: DrawingTool = .pencil
    @Published var color: PaintColor = .black
    @Published var strokeMode: Stroke.Mode = .thick
    @Published var fillEnabled: Bool = false
    @Published var showGrid: Bool = false

    // MARK: - Drawing title (feeds window title, save filename, and rpaint `title`)

    @Published var title: String = "Untitled Roost scratchpad drawing"

    // MARK: - Etch pen (normalized head + pen state; mirrors the web tool)

    @Published var etchU: Double = 0.5
    @Published var etchV: Double = 0.5
    @Published var etchPen: Bool = false
    @Published var etchStep: Double = 0.018
    private var etchActiveIndex: Int? = nil

    // MARK: - Canvas navigation sensitivity (scroll pan + zoom speed)
    // 0.25 = sluggish, 1.0 = default, 4.0 = zippy
    @Published var scrollSensitivity: Double = 1.0

    // MARK: - Canvas viewport (shared so the title-bar zoom controls can drive it)
    let viewport = CanvasViewport()

    // MARK: - Trace reference image (transient guide — never a stroke, never serialized)

    @Published var traceVisible: Bool = true
    @Published var traceOpacity: Double = 0.35
    @Published var traceGrayscale: Bool = false
    @Published var traceInvert: Bool = false
    @Published private(set) var traceImage: NSImage? = nil
    @Published private(set) var traceRender: CGImage? = nil   // gray/invert-processed, cached

    func loadTraceImagePanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose a reference image to trace"
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .image]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }
        setTraceImage(img)
    }

    func setTraceImage(_ img: NSImage?) {
        traceImage = img
        if img != nil { traceVisible = true }
        rebuildTraceRender()
    }

    func clearTrace() {
        traceImage = nil
        traceRender = nil
    }

    func toggleTraceGrayscale() { traceGrayscale.toggle(); rebuildTraceRender() }
    func toggleTraceInvert()    { traceInvert.toggle();    rebuildTraceRender() }

    func adjustTraceOpacity(_ delta: Double) {
        traceOpacity = max(0, min(1, traceOpacity + delta))
    }

    private func rebuildTraceRender() {
        guard let img = traceImage,
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            traceRender = nil; return
        }
        guard traceGrayscale || traceInvert else { traceRender = cg; return }
        var ci = CIImage(cgImage: cg)
        if traceGrayscale { ci = ci.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0]) }
        if traceInvert    { ci = ci.applyingFilter("CIColorInvert", parameters: [:]) }
        let context = CIContext(options: nil)
        traceRender = context.createCGImage(ci, from: ci.extent) ?? cg
    }

    // MARK: - Live drawing (updated during drag gesture)

    @Published var livePoints: [CGPoint] = []   // pencil / eraser in-progress
    @Published var shapeStart: CGPoint? = nil   // shape tools
    @Published var shapeCurrent: CGPoint? = nil // shape tools — constrained end

    // MARK: - File

    @Published var currentURL: URL? = nil
    @Published var isDirty: Bool = false
    private var savedStrokeIDs: [UUID] = []

    // Recompute isDirty by comparing current stroke IDs to the last-saved snapshot.
    // Means undo-to-saved-state correctly clears the dirty indicator.
    private func refreshDirty() {
        isDirty = strokes.map(\.id) != savedStrokeIDs
    }

    var windowTitle: String {
        let base: String
        if let url = currentURL {
            base = url.lastPathComponent
        } else {
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            base = t.isEmpty ? "Untitled.rpaint.json" : t
        }
        return isDirty ? "• \(base)" : base
    }

    // MARK: - Live stats

    var strokeCount: Int { strokes.count }
    var pointCount:  Int { strokes.reduce(0) { $0 + $1.points.count } }

    // MARK: - Live drawing lifecycle

    func beginLive(at pt: CGPoint) {
        switch tool {
        case .pencil, .eraser:
            livePoints = [pt]
        case .line, .rect, .ellipse:
            shapeStart   = pt
            shapeCurrent = pt
        }
    }

    func updateLive(to pt: CGPoint, shift: Bool) {
        switch tool {
        case .pencil, .eraser:
            livePoints.append(pt)
        case .line, .rect, .ellipse:
            shapeCurrent = shift && shapeStart != nil
                ? applyConstraint(start: shapeStart!, end: pt, tool: tool)
                : pt
        }
    }

    func commitLive() {
        defer {
            livePoints   = []
            shapeStart   = nil
            shapeCurrent = nil
        }

        let c = tool == .eraser ? PaintColor.white  : color
        let m = tool == .eraser ? Stroke.Mode.thick : strokeMode
        var newStrokes: [Stroke] = []

        switch tool {
        case .pencil, .eraser:
            guard !livePoints.isEmpty else { return }
            newStrokes.append(Stroke(color: c, mode: m,
                                     points: livePoints.map { normalize($0) }))

        case .line:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            guard hypot(e.x - s.x, e.y - s.y) >= 2 else { return }  // skip click-in-place
            newStrokes.append(Stroke(color: c, mode: m,
                                     points: [normalize(s), normalize(e)]))

        case .rect:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            guard abs(e.x - s.x) >= 2 && abs(e.y - s.y) >= 2 else { return }  // skip degenerate
            let outline = [s, CGPoint(x: e.x, y: s.y), e,
                           CGPoint(x: s.x, y: e.y), s]
            newStrokes.append(Stroke(color: c, mode: m,
                                     points: outline.map { normalize($0) }))
            if fillEnabled {
                for line in scribbleFillRect(x0: s.x, y0: s.y, x1: e.x, y1: e.y,
                                              spacing: THIN_PX) {
                    newStrokes.append(Stroke(color: c, mode: .thin,
                                             points: line.map { normalize($0) }))
                }
            }

        case .ellipse:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            guard abs(e.x - s.x) >= 2 && abs(e.y - s.y) >= 2 else { return }  // skip degenerate
            let pts = ellipsePoints(x0: s.x, y0: s.y, x1: e.x, y1: e.y)
            newStrokes.append(Stroke(color: c, mode: m,
                                     points: pts.map { normalize($0) }))
            if fillEnabled {
                for line in scribbleFillEllipse(x0: s.x, y0: s.y, x1: e.x, y1: e.y,
                                                 spacing: THIN_PX) {
                    newStrokes.append(Stroke(color: c, mode: .thin,
                                             points: line.map { normalize($0) }))
                }
            }
        }

        guard !newStrokes.isEmpty else { return }
        if !redoStack.isEmpty { redoStack = [] }
        strokes.append(contentsOf: newStrokes)
        undoGroups.append(newStrokes.count)
        refreshDirty()
    }

    // MARK: - Undo / Redo

    var canUndo: Bool { !undoGroups.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let count = undoGroups.popLast() else { return }
        let removed = Array(strokes.suffix(count))
        strokes.removeLast(count)
        redoStack.append(removed)
        refreshDirty()
    }

    func redo() {
        guard let group = redoStack.popLast() else { return }
        strokes.append(contentsOf: group)
        undoGroups.append(group.count)
        refreshDirty()
    }

    // MARK: - Etch pen (Etch-A-Sketch–style: move a normalized head; pen-down lays a continuous stroke)

    func toggleEtchPen() { setEtchPen(!etchPen) }

    func setEtchPen(_ on: Bool) {
        guard on != etchPen else { return }
        etchPen = on
        if on { beginEtchStroke() } else { finalizeEtchStroke() }
    }

    private func beginEtchStroke() {
        guard etchActiveIndex == nil else { return }
        if !redoStack.isEmpty { redoStack = [] }
        strokes.append(Stroke(color: color, mode: strokeMode,
                              points: [(x: round4(etchU), y: round4(etchV))]))
        etchActiveIndex = strokes.count - 1
        refreshDirty()
    }

    private func finalizeEtchStroke() {
        guard let idx = etchActiveIndex else { return }
        etchActiveIndex = nil
        guard idx < strokes.count else { return }
        if strokes[idx].points.count == 1 {            // lone dot → add a 2nd point so it replays
            let p0 = strokes[idx].points[0]
            strokes[idx].points.append((x: round4(clamp01(p0.x + 0.001)), y: p0.y))
        }
        undoGroups.append(1)
        refreshDirty()
    }

    /// Move the etch head to a normalized point; if the pen is down, extend the active stroke.
    func moveEtchTo(u: Double, v: Double) {
        etchU = round4(clamp01(u))
        etchV = round4(clamp01(v))
        guard etchPen else { return }
        beginEtchStroke()
        guard let idx = etchActiveIndex, idx < strokes.count else { return }
        let pt = (x: etchU, y: etchV)
        if let last = strokes[idx].points.last,
           abs(last.x - pt.x) + abs(last.y - pt.y) > 0.0001 {
            strokes[idx].points.append(pt)
            refreshDirty()
        }
    }

    func moveEtch(_ dir: EtchDirection, multiplier: Double = 1) {
        let step = etchStep * multiplier
        switch dir {
        case .up:    moveEtchTo(u: etchU,        v: etchV - step)
        case .down:  moveEtchTo(u: etchU,        v: etchV + step)
        case .left:  moveEtchTo(u: etchU - step, v: etchV)
        case .right: moveEtchTo(u: etchU + step, v: etchV)
        }
    }

    func centerEtch() { moveEtchTo(u: 0.5, v: 0.5) }

    /// Shake-to-clear (Etch-A-Sketch metaphor) — confirms first, like Clear.
    func shake() {
        if strokes.isEmpty { etchU = 0.5; etchV = 0.5; etchActiveIndex = nil; return }
        let alert = NSAlert()
        alert.messageText = "Shake to clear?"
        alert.informativeText = "Erase all \(strokes.count) stroke\(strokes.count == 1 ? "" : "s")?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Shake")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        strokes = []; undoGroups = []; redoStack = []
        etchActiveIndex = nil
        etchU = 0.5; etchV = 0.5
        refreshDirty()
    }

    func newDrawing() {
        if isDirty {
            let alert = NSAlert()
            alert.messageText = "Save changes before starting a new drawing?"
            let saveCount = strokes.count
            alert.informativeText = "\(saveCount) stroke\(saveCount == 1 ? "" : "s") will be lost."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                save()
                if isDirty { return }  // save was cancelled (e.g. Save As dismissed)
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        strokes        = []
        undoGroups     = []
        redoStack      = []
        currentURL     = nil
        savedStrokeIDs = []
        isDirty        = false
        etchActiveIndex = nil
        etchPen        = false
        etchU = 0.5; etchV = 0.5
    }

    func clearAll() {
        guard !strokes.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Clear Canvas"
        alert.informativeText = "Remove all \(strokes.count) stroke\(strokes.count == 1 ? "" : "s")? This cannot be undone."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        strokes    = []
        undoGroups = []
        redoStack  = []
        refreshDirty()
    }

    // MARK: - File I/O

    func open() {
        if isDirty {
            let alert = NSAlert()
            alert.messageText = "Save changes before opening another drawing?"
            let count = strokes.count
            alert.informativeText = "\(count) stroke\(count == 1 ? "" : "s") will be lost."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                save()
                if isDirty { return }  // save was cancelled
            case .alertSecondButtonReturn: break
            default: return
            }
        }

        let panel = NSOpenPanel()
        panel.title = "Open .rpaint.json"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let loaded = try loadStrokes(from: url)
            strokes        = loaded
            undoGroups     = []     // opening a file is not undoable
            redoStack      = []
            currentURL     = url
            savedStrokeIDs = strokes.map(\.id)
            isDirty        = false
            if let t = loadTitle(from: url) { title = t }
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func save() {
        if let url = currentURL { saveTo(url) } else { saveAs() }
    }

    func saveAs() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = currentURL?.lastPathComponent ?? (suggestedFileName() + ".rpaint.json")
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveTo(url)
    }

    /// A filesystem-safe filename derived from the drawing title.
    private func suggestedFileName() -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = t.isEmpty ? "art" : t
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(base.unicodeScalars.filter { allowed.contains($0) })
                        .replacingOccurrences(of: " ", with: "_")
        return cleaned.isEmpty ? "art" : cleaned
    }

    private func saveTo(_ url: URL) {
        do {
            try saveStrokes(strokes, title: title, to: url)
            currentURL     = url
            savedStrokeIDs = strokes.map(\.id)
            isDirty        = false
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func exportPNG() {
        let panel = NSSavePanel()
        var base = currentURL?.deletingPathExtension()
        if base?.pathExtension.lowercased() == "rpaint" { base = base?.deletingPathExtension() }
        panel.nameFieldStringValue = (base?.lastPathComponent ?? "art") + ".png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = renderToPNG(strokes: strokes, size: CANVAS_SIZE)
            try data.write(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Save the execution manual as Markdown — mirrors the web tool's "Manual" button.
    /// (The reference trace image is excluded automatically; only `strokes` are used.)
    func saveManual() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFileName() + ".scratchpad-manual.md"
        if let md = UTType(filenameExtension: "md") { panel.allowedContentTypes = [md] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try executionManualMarkdown(strokes: strokes, title: title)
                .write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

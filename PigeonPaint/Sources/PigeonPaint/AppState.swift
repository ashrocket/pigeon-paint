import SwiftUI
import AppKit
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

    // MARK: - Canvas navigation sensitivity (scroll pan + zoom speed)
    // 0.25 = sluggish, 1.0 = default, 4.0 = zippy
    @Published var scrollSensitivity: Double = 1.0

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
        let name = currentURL?.lastPathComponent ?? "Untitled.rpaint.json"
        return isDirty ? "• \(name)" : name
    }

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
        panel.nameFieldStringValue = currentURL?.lastPathComponent ?? "art.rpaint.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveTo(url)
    }

    private func saveTo(_ url: URL) {
        do {
            try saveStrokes(strokes, to: url)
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
}

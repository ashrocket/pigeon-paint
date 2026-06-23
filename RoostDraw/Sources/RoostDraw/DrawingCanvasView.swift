import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers

// MARK: - Canvas viewport (Observable so mutations from NSEvent bridge trigger redraws)

@Observable
final class CanvasViewport: @unchecked Sendable {
    var scale: CGFloat       = 1.0
    var offset: CGPoint      = CGPoint(x: 16, y: 16)
    var size: CGSize         = .zero
    var sensitivity: Double  = 1.0  // scroll pan + zoom speed multiplier

    func applyZoom(factor: CGFloat) {
        let newScale = max(0.25, min(8.0, scale * factor))
        let cx = size.width  / 2
        let cy = size.height / 2
        let lcx = cx == 0 ? 0 : (cx - offset.x) / scale
        let lcy = cy == 0 ? 0 : (cy - offset.y) / scale
        scale  = newScale
        offset = CGPoint(x: cx - lcx * newScale, y: cy - lcy * newScale)
    }

    func resetZoom(to newScale: CGFloat = 1.0) {
        scale = max(0.25, min(8.0, newScale))
        offset = CGPoint(x: (size.width  - CANVAS_F * scale) / 2,
                         y: (size.height - CANVAS_F * scale) / 2)
    }
}

// MARK: - Scroll / zoom bridge (NSEvent → MainActor → CanvasViewport)

private final class ScrollBridge: @unchecked Sendable {
    var viewport: CanvasViewport?
    private var token: Any?

    func start(viewport: CanvasViewport) {
        self.viewport = viewport
        token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let hasPrecise = event.hasPreciseScrollingDeltas
            let dx = hasPrecise ? event.scrollingDeltaX : event.deltaX * 7
            let dy = hasPrecise ? event.scrollingDeltaY : event.deltaY * 7
            let isZoom = event.modifierFlags.contains(.command)
            DispatchQueue.main.async { [weak self] in
                guard let vp = self?.viewport else { return }
                let s = CGFloat(vp.sensitivity)
                if isZoom {
                    let zoomFactor: CGFloat = dy > 0 ? 1 / (1 + 0.1 * s) : (1 + 0.1 * s)
                    vp.applyZoom(factor: zoomFactor)
                } else {
                    vp.offset.x += dx * s
                    vp.offset.y += dy * s
                }
            }
            return event
        }
    }

    func stop() {
        if let t = token { NSEvent.removeMonitor(t); token = nil }
    }

    deinit { stop() }
}

// MARK: - Drawing canvas view

struct DrawingCanvasView: View {
    @EnvironmentObject private var state: AppState

    private var viewport: CanvasViewport { state.viewport }
    @State private var scrollBridge = ScrollBridge()

    // Gesture state: what mode is the current drag in?
    @State private var dragMode: DragMode = .idle
    @State private var panAnchorOffset: CGPoint = .zero
    @State private var panAnchorStart:  CGPoint = .zero

    // Magnification anchor (reset to nil when gesture ends)
    @GestureState private var magnifyBase: (scale: CGFloat, offset: CGPoint)? = nil

    @FocusState private var isFocused: Bool

    private enum DragMode { case idle, drawing, panning }
    private let cf = CANVAS_F

    // MARK: - Coordinate helpers

    private func viewToCanvas(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: (pt.x - viewport.offset.x) / viewport.scale,
                y: (pt.y - viewport.offset.y) / viewport.scale)
    }

    private func clamped(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: max(0, min(cf, pt.x)), y: max(0, min(cf, pt.y)))
    }

    // Arrow-key etch nudge with modifier-scaled step (Shift ≈3×, Option ≈¼×).
    private func etchKey(_ dir: EtchDirection) {
        let m = NSEvent.modifierFlags
        let mult: Double = m.contains(.shift) ? 4 : (m.contains(.option) ? 0.25 : 1)
        state.moveEtch(dir, multiplier: mult)
    }

    // Load a dropped image (from Finder or another app) as the trace reference.
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first else { return false }
        for type in [UTType.png, .jpeg, .tiff, .heic, .image] {
            if p.hasItemConformingToTypeIdentifier(type.identifier) {
                p.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                    if let data, let img = NSImage(data: data) {
                        Task { @MainActor in state.setTraceImage(img) }
                    }
                }
                return true
            }
        }
        if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let d = item as? Data { url = URL(dataRepresentation: d, relativeTo: nil) }
                else if let u = item as? URL { url = u }
                if let url, let img = NSImage(contentsOf: url) {
                    Task { @MainActor in state.setTraceImage(img) }
                }
            }
            return true
        }
        return false
    }

    // MARK: - Rendering helpers

    private func drawStroke(_ stroke: Stroke, into ctx: inout GraphicsContext) {
        let pts = stroke.points.map { CGPoint(x: $0.x * cf, y: $0.y * cf) }
        guard !pts.isEmpty else { return }
        let lw    = stroke.mode == .thick ? THICK_PX : THIN_PX
        let color = Color(nsColor: stroke.color.nsColor)

        var path = Path()
        if pts.count == 1 {
            let r = lw / 2
            path.addEllipse(in: CGRect(x: pts[0].x - r, y: pts[0].y - r,
                                        width: lw, height: lw))
            ctx.fill(path, with: .color(color))
        } else {
            path.move(to: pts[0])
            pts.dropFirst().forEach { path.addLine(to: $0) }
            ctx.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawLivePreview(
        tool: DrawingTool, color: PaintColor, mode: Stroke.Mode,
        livePoints: [CGPoint], shapeStart: CGPoint?, shapeCurrent: CGPoint?,
        into ctx: inout GraphicsContext
    ) {
        let lw  = mode == .thick ? THICK_PX : THIN_PX
        let col = Color(nsColor: color.nsColor)
        let sty = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)

        switch tool {
        case .pencil, .eraser:
            guard !livePoints.isEmpty else { return }
            var path = Path()
            if livePoints.count == 1 {
                let r = lw / 2
                path.addEllipse(in: CGRect(x: livePoints[0].x - r, y: livePoints[0].y - r,
                                            width: lw, height: lw))
                ctx.fill(path, with: .color(col))
            } else {
                path.move(to: livePoints[0])
                livePoints.dropFirst().forEach { path.addLine(to: $0) }
                ctx.stroke(path, with: .color(col), style: sty)
            }

        case .line:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            var path = Path(); path.move(to: s); path.addLine(to: e)
            ctx.stroke(path, with: .color(col), style: sty)

        case .rect:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            let r = CGRect(x: min(s.x, e.x), y: min(s.y, e.y),
                           width: abs(e.x - s.x), height: abs(e.y - s.y))
            ctx.stroke(Path(r), with: .color(col), style: sty)

        case .ellipse:
            guard let s = shapeStart, let e = shapeCurrent else { return }
            let r = CGRect(x: min(s.x, e.x), y: min(s.y, e.y),
                           width: abs(e.x - s.x), height: abs(e.y - s.y))
            ctx.stroke(Path(ellipseIn: r), with: .color(col), style: sty)
        }
    }

    // MARK: - Gestures

    // Combined draw + pan gesture: Option held = pan, otherwise draw
    private var combinedDragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                switch dragMode {
                case .idle:
                    if NSEvent.modifierFlags.contains(.option) {
                        dragMode = .panning
                        panAnchorOffset = viewport.offset
                        panAnchorStart  = value.startLocation
                    } else {
                        dragMode = .drawing
                        let pt = clamped(viewToCanvas(value.location))
                        state.beginLive(at: pt)
                    }

                case .drawing:
                    let shift = NSEvent.modifierFlags.contains(.shift)
                    state.updateLive(to: clamped(viewToCanvas(value.location)), shift: shift)

                case .panning:
                    viewport.offset = CGPoint(
                        x: panAnchorOffset.x + value.location.x - panAnchorStart.x,
                        y: panAnchorOffset.y + value.location.y - panAnchorStart.y
                    )
                }
            }
            .onEnded { _ in
                if dragMode == .drawing { state.commitLive() }
                dragMode = .idle
            }
    }

    // Pinch-to-zoom, anchored at view center
    private var magnifyGesture: some Gesture {
        MagnificationGesture()
            .updating($magnifyBase) { _, stored, _ in
                if stored == nil { stored = (viewport.scale, viewport.offset) }
            }
            .onChanged { value in
                guard let base = magnifyBase else { return }
                let newScale = max(0.25, min(8.0, base.scale * value))
                let cx = viewport.size.width  / 2
                let cy = viewport.size.height / 2
                let lcx = base.scale == 0 ? 0 : (cx - base.offset.x) / base.scale
                let lcy = base.scale == 0 ? 0 : (cy - base.offset.y) / base.scale
                viewport.scale  = newScale
                viewport.offset = CGPoint(x: cx - lcx * newScale, y: cy - lcy * newScale)
            }
    }

    // MARK: - Body

    var body: some View {
        // Snapshot value types for the @Sendable Canvas closure
        let strokes       = state.strokes
        let livePoints    = state.livePoints
        let shapeStart    = state.shapeStart
        let shapeCurrent  = state.shapeCurrent
        let tool          = state.tool
        let drawColor     = tool == .eraser ? PaintColor.white  : state.color
        let drawMode      = tool == .eraser ? Stroke.Mode.thick : state.strokeMode
        let _scale        = viewport.scale
        let _offset       = viewport.offset
        let etchU         = state.etchU
        let etchV         = state.etchV
        let etchPenDown   = state.etchPen
        let showGrid      = state.showGrid
        let traceRender   = state.traceRender
        let traceVisible  = state.traceVisible
        let traceOpacity  = state.traceOpacity

        GeometryReader { geo in
            Canvas { context, _ in
                var ctx = context
                ctx.translateBy(x: _offset.x, y: _offset.y)
                ctx.scaleBy(x: _scale, y: _scale)

                ctx.fill(Path(CGRect(x: 0, y: 0, width: CANVAS_F, height: CANVAS_F)),
                         with: .color(.white))

                // Trace reference image — dimmed, behind the strokes (contain-fit, centered)
                if let cg = traceRender, traceVisible, traceOpacity > 0 {
                    let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
                    if iw > 0 && ih > 0 {
                        let s = min(CANVAS_F / iw, CANVAS_F / ih)
                        let w = iw * s, h = ih * s
                        let rect = CGRect(x: (CANVAS_F - w) / 2, y: (CANVAS_F - h) / 2, width: w, height: h)
                        var tctx = ctx
                        tctx.opacity = traceOpacity
                        tctx.draw(Image(decorative: cg, scale: 1), in: rect)
                    }
                }

                if showGrid {
                    let divisions = 20
                    let step = CANVAS_F / CGFloat(divisions)
                    var grid = Path()
                    for i in 1..<divisions {
                        let p = CGFloat(i) * step
                        grid.move(to: CGPoint(x: p, y: 0));  grid.addLine(to: CGPoint(x: p, y: CANVAS_F))
                        grid.move(to: CGPoint(x: 0, y: p));  grid.addLine(to: CGPoint(x: CANVAS_F, y: p))
                    }
                    ctx.stroke(grid, with: .color(.gray.opacity(0.18)),
                               style: StrokeStyle(lineWidth: 1 / _scale))
                }

                for stroke in strokes {
                    drawStroke(stroke, into: &ctx)
                }

                drawLivePreview(
                    tool: tool, color: drawColor, mode: drawMode,
                    livePoints: livePoints,
                    shapeStart: shapeStart, shapeCurrent: shapeCurrent,
                    into: &ctx
                )

                ctx.stroke(
                    Path(CGRect(x: 0, y: 0, width: CANVAS_F, height: CANVAS_F)),
                    with: .color(.gray.opacity(0.4)),
                    style: StrokeStyle(lineWidth: 1 / _scale)
                )

                // Etch head crosshair (red when pen down, blue when up) — matches the web tool
                let ex = etchU * CANVAS_F
                let ey = etchV * CANVAS_F
                let etchColor = Color(nsColor: (etchPenDown ? PaintColor.red : PaintColor.blue).nsColor)
                let cw: CGFloat = 1.5 / _scale
                var cross = Path()
                cross.move(to: CGPoint(x: ex - 9, y: ey)); cross.addLine(to: CGPoint(x: ex + 9, y: ey))
                cross.move(to: CGPoint(x: ex, y: ey - 9)); cross.addLine(to: CGPoint(x: ex, y: ey + 9))
                ctx.stroke(cross, with: .color(etchColor), style: StrokeStyle(lineWidth: cw))
                ctx.stroke(Path(ellipseIn: CGRect(x: ex - 5, y: ey - 5, width: 10, height: 10)),
                           with: .color(etchColor), style: StrokeStyle(lineWidth: cw))
            }
            .gesture(combinedDragGesture)
            .gesture(magnifyGesture)
            .onChange(of: geo.size)                  { _, v in viewport.size = v }
            .onChange(of: state.scrollSensitivity)   { _, v in viewport.sensitivity = v }
            .onAppear {
                viewport.size        = geo.size
                viewport.sensitivity = state.scrollSensitivity
                // Center and fit canvas to available space on first launch
                let padding: CGFloat = 24
                let fitScale = min(
                    (geo.size.width  - padding * 2) / CANVAS_F,
                    (geo.size.height - padding * 2) / CANVAS_F,
                    1.0  // never enlarge past 1:1 on launch
                )
                viewport.scale  = max(0.25, fitScale)
                viewport.offset = CGPoint(
                    x: (geo.size.width  - CANVAS_F * viewport.scale) / 2,
                    y: (geo.size.height - CANVAS_F * viewport.scale) / 2
                )
                scrollBridge.start(viewport: viewport)
                isFocused = true
            }
            .onDisappear { scrollBridge.stop() }
        }
        // Key handlers at the focusable GeometryReader level (not inside the Canvas child)
        // so they receive events when this view is focused.
        .onKeyPress("=") { viewport.applyZoom(factor: 1.25); return .handled }
        .onKeyPress("+") { viewport.applyZoom(factor: 1.25); return .handled }
        .onKeyPress("-") { viewport.applyZoom(factor: 0.8);  return .handled }
        .onKeyPress("0") {
            let s = min(viewport.size.width - 32, viewport.size.height - 32) / CANVAS_F
            viewport.scale  = max(0.25, min(8.0, s))
            viewport.offset = CGPoint(
                x: (viewport.size.width  - CANVAS_F * viewport.scale) / 2,
                y: (viewport.size.height - CANVAS_F * viewport.scale) / 2
            )
            return .handled
        }
        .onKeyPress("p") { state.tool = .pencil;  return .handled }
        .onKeyPress("l") { state.tool = .line;    return .handled }
        .onKeyPress("r") { state.tool = .rect;    return .handled }
        .onKeyPress("o") { state.tool = .ellipse; return .handled }
        .onKeyPress("e") { state.tool = .eraser;  return .handled }
        .onKeyPress("f") { state.fillEnabled.toggle(); return .handled }
        .onKeyPress("g") { state.showGrid.toggle();   return .handled }
        .onKeyPress("t") {
            state.strokeMode = state.strokeMode == .thick ? .thin : .thick
            return .handled
        }
        .onKeyPress("1") { state.color = .black;  return .handled }
        .onKeyPress("2") { state.color = .white;  return .handled }
        .onKeyPress("3") { state.color = .red;    return .handled }
        .onKeyPress("4") { state.color = .blue;   return .handled }
        .onKeyPress("5") { state.color = .green;  return .handled }
        .onKeyPress("6") { state.color = .yellow; return .handled }
        .onKeyPress(.space)      { state.toggleEtchPen(); return .handled }
        .onKeyPress(.upArrow)    { etchKey(.up);    return .handled }
        .onKeyPress(.downArrow)  { etchKey(.down);  return .handled }
        .onKeyPress(.leftArrow)  { etchKey(.left);  return .handled }
        .onKeyPress(.rightArrow) { etchKey(.right); return .handled }
        .onKeyPress("b") { if state.traceImage != nil { state.traceVisible.toggle() }; return .handled }
        .onKeyPress("[") { state.adjustTraceOpacity(-0.05); return .handled }
        .onKeyPress("]") { state.adjustTraceOpacity(0.05);  return .handled }
        .onDrop(of: [.image, .fileURL], isTargeted: nil) { providers in handleDrop(providers) }
        .onPasteCommand(of: [UTType.image]) { _ in
            if let img = NSImage(pasteboard: .general) { state.setTraceImage(img) }
        }
        .focusable()
        .focused($isFocused)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

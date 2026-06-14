import SwiftUI
import AppKit
import Observation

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

    @State private var viewport     = CanvasViewport()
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

        GeometryReader { geo in
            Canvas { context, _ in
                var ctx = context
                ctx.translateBy(x: _offset.x, y: _offset.y)
                ctx.scaleBy(x: _scale, y: _scale)

                ctx.fill(Path(CGRect(x: 0, y: 0, width: CANVAS_F, height: CANVAS_F)),
                         with: .color(.white))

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
        .focusable()
        .focused($isFocused)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

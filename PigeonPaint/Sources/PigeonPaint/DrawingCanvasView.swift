import SwiftUI
import AppKit

struct DrawingCanvasView: View {
    @EnvironmentObject private var state: AppState

    // View transform — canvas origin in view-local space
    @State private var scale: CGFloat  = 1.0
    @State private var offset: CGPoint = CGPoint(x: 16, y: 16)
    @State private var viewSize: CGSize = .zero

    // Gesture state: what mode is the current drag in?
    @State private var dragMode: DragMode = .idle
    @State private var panAnchorOffset: CGPoint = .zero
    @State private var panAnchorStart: CGPoint = .zero

    // Magnification anchor (reset to nil when gesture ends)
    @GestureState private var magnifyBase: (scale: CGFloat, offset: CGPoint)? = nil

    private enum DragMode { case idle, drawing, panning }
    private let cf = CANVAS_F

    // MARK: - Coordinate helpers

    private func viewToCanvas(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: (pt.x - offset.x) / scale, y: (pt.y - offset.y) / scale)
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
                        panAnchorOffset = offset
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
                    offset = CGPoint(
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
                if stored == nil { stored = (scale, offset) }
            }
            .onChanged { value in
                guard let base = magnifyBase else { return }
                let newScale = max(0.25, min(8.0, base.scale * value))
                let cx = viewSize.width  / 2
                let cy = viewSize.height / 2
                let lcx = (cx - base.offset.x) / base.scale
                let lcy = (cy - base.offset.y) / base.scale
                scale  = newScale
                offset = CGPoint(x: cx - lcx * newScale, y: cy - lcy * newScale)
            }
    }

    // MARK: - Zoom helpers (also called by keyboard shortcuts)

    func zoomIn()  { applyZoom(factor: 1.25) }
    func zoomOut() { applyZoom(factor: 0.8)  }
    func zoomFit() {
        guard viewSize != .zero else { return }
        let s = min(viewSize.width - 32, viewSize.height - 32) / cf
        scale  = max(0.25, min(8.0, s))
        offset = CGPoint(x: (viewSize.width  - cf * scale) / 2,
                         y: (viewSize.height - cf * scale) / 2)
    }

    private func applyZoom(factor: CGFloat) {
        let newScale = max(0.25, min(8.0, scale * factor))
        let cx = viewSize.width  / 2
        let cy = viewSize.height / 2
        let lcx = (cx - offset.x) / scale
        let lcy = (cy - offset.y) / scale
        scale  = newScale
        offset = CGPoint(x: cx - lcx * newScale, y: cy - lcy * newScale)
    }

    // MARK: - Body

    var body: some View {
        // Snapshot value types for the Canvas @Sendable closure
        let strokes       = state.strokes
        let livePoints    = state.livePoints
        let shapeStart    = state.shapeStart
        let shapeCurrent  = state.shapeCurrent
        let tool          = state.tool
        let drawColor     = tool == .eraser ? PaintColor.white  : state.color
        let drawMode      = tool == .eraser ? Stroke.Mode.thick : state.strokeMode
        let _scale        = scale
        let _offset       = offset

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
            .onChange(of: geo.size) { _, newSize in viewSize = newSize }
            .onAppear { viewSize = geo.size }
            // Keyboard zoom (view must be focusable)
            .onKeyPress("=") { zoomIn();  return .handled }
            .onKeyPress("-") { zoomOut(); return .handled }
            .onKeyPress("0") { zoomFit(); return .handled }
        }
        .focusable()
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

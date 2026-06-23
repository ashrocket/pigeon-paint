import Foundation

// Swift port of the web viewer's execution-manual generation (roost_sim/viewer.html:
// totalActionCount / strokeComputerActions / manualData / manualMarkdown), so the
// native inspector's preview and the saved .md match the web tool.

/// Approximate computer-use mouse actions for one stroke (mirrors strokeComputerActions).
private func actionCount(for stroke: Stroke) -> Int {
    let thin = stroke.mode == .thin
    var c = 2                                   // mouse_move + left_mouse_down
    if thin { c += 1 }                          // settle wait
    let extra = max(0, stroke.points.count - 1)
    c += extra * (thin ? 2 : 1)                 // each move (+wait if thin)
    c += 2                                       // left_mouse_up + end wait
    return c
}

func totalActionCount(_ strokes: [Stroke]) -> Int {
    strokes.reduce(0) { $0 + actionCount(for: $1) }
}

private func executionManualObject(strokes: [Stroke], title: String) -> [String: Any] {
    let strokeArrays: [[Any]] = strokes.map {
        [$0.color.rawValue, $0.mode.rawValue, $0.points.map { [$0.x, $0.y] }]
    }
    var execution: [[String: Any]] = []
    var lastColor: String? = nil
    for (i, s) in strokes.enumerated() {
        if s.color.rawValue != lastColor {
            execution.append(["type": "select_color",
                              "color": s.color.rawValue,
                              "coordinate": "swatches.\(s.color.rawValue)"])
            lastColor = s.color.rawValue
        }
        execution.append([
            "type": "stroke",
            "stroke_index": i,
            "color": s.color.rawValue,
            "mode": s.mode.rawValue,
            "pace": s.mode == .thin
                ? "slow; wait 0.04 seconds between points"
                : "fast continuous movement",
            "points": s.points.map { [$0.x, $0.y] },
        ])
    }
    return [
        "version": 1,
        "format": "roost.execution-manual",
        "kind": "roost-scratchpad-execution-manual",
        "title": title,
        "target": ["platform": "macOS", "app": "Roost", "surface": "scratchpad",
                   "automation": "computer-use-mouse"],
        "coordinate_formula": [
            "x": "canvas_top_left.x + u * (canvas_bottom_right.x - canvas_top_left.x)",
            "y": "canvas_top_left.y + v * (canvas_bottom_right.y - canvas_top_left.y)",
        ],
        "pacing": ["colorSwitchWaitSec": 0.15, "mouseDownSettleSec": 0.05,
                   "thinInterMoveWaitSec": 0.04, "thickInterMoveWaitSec": 0,
                   "strokeEndWaitSec": 0.1],
        "calibration": [
            "Open Roost on macOS and open the message scratchpad.",
            "Record canvas_top_left and canvas_bottom_right (drawable square corners).",
            "Record swatch centers: black, white, red, blue, green, yellow.",
            "Thin strokes move slowly with waits; thick strokes move continuously.",
        ],
        "default_swatch_order": PaintColor.allCases.map { $0.rawValue },
        "drawing": ["version": 1, "format": "roost-rpaint", "title": title,
                    "strokes": strokeArrays],
        "execution": execution,
    ]
}

/// Full markdown manual matching the web's manualMarkdown().
func executionManualMarkdown(strokes: [Stroke], title rawTitle: String) -> String {
    let t = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    let title = t.isEmpty ? "Untitled Roost scratchpad drawing" : t
    let palette = PaintColor.allCases.map { $0.rawValue }.joined(separator: ", ")
    let obj = executionManualObject(strokes: strokes, title: title)
    let payload = (try? JSONSerialization.data(withJSONObject: obj,
                                               options: [.prettyPrinted, .sortedKeys]))
        .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    return """
    # \(title)

    Roost scratchpad execution manual for macOS computer-use mouse control.

    ## Calibration

    1. Open Roost on macOS and open the message scratchpad.
    2. Record the drawable canvas top-left and bottom-right points.
    3. Record the six swatch centers: black, white, red, blue, green, yellow.
    4. Convert each normalized point with:
       - x = canvas_top_left.x + u * (canvas_bottom_right.x - canvas_top_left.x)
       - y = canvas_top_left.y + v * (canvas_bottom_right.y - canvas_top_left.y)
    5. For thin strokes, wait 0.04 seconds between mouse moves. For thick strokes, move continuously.

    ## Summary

    - Strokes: \(strokes.count)
    - Approximate computer-use actions: \(totalActionCount(strokes))
    - Palette: \(palette)

    ## Loadable Payload

    ```json
    \(payload)
    ```
    """
}

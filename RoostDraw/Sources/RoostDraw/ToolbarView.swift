import SwiftUI

struct ToolbarView: View {
    @EnvironmentObject private var state: AppState

    private let tools: [DrawingTool] = [.pencil, .line, .rect, .ellipse, .eraser]
    private var twoCol: [GridItem] {
        [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
    }
    private var sixCol: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4), count: 6)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                macPaint
                palette
                edit
                EtchSection()
                trace
                files
            }
            .padding(12)
        }
        .frame(width: 190)
        .background(Theme.panel)
    }

    // MARK: - MacPaint

    private var macPaint: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("MacPaint")
            LazyVGrid(columns: twoCol, spacing: 6) {
                ForEach(tools, id: \.self) { t in
                    WebButton(label: t.displayName, active: state.tool == t) { state.tool = t }
                }
                WebButton(label: "Fill",
                          active: state.fillEnabled && (state.tool == .rect || state.tool == .ellipse)) {
                    state.fillEnabled.toggle()
                }
            }
        }
    }

    // MARK: - Palette

    private var palette: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("Palette")
            LazyVGrid(columns: sixCol, spacing: 4) {
                ForEach(PaintColor.allCases, id: \.self) { c in
                    ColorSwatch(color: c, selected: state.color == c && state.tool != .eraser) {
                        state.color = c
                    }
                }
            }
            LazyVGrid(columns: twoCol, spacing: 6) {
                WebButton(label: "Thick",
                          active: state.strokeMode == .thick || state.tool == .eraser) {
                    state.strokeMode = .thick
                }
                WebButton(label: "Thin",
                          active: state.strokeMode == .thin && state.tool != .eraser) {
                    state.strokeMode = .thin
                }
            }
        }
    }

    // MARK: - Edit

    private var edit: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("Edit")
            LazyVGrid(columns: twoCol, spacing: 6) {
                WebButton(label: "Undo", disabled: !state.canUndo) { state.undo() }
                WebButton(label: "Redo", disabled: !state.canRedo) { state.redo() }
                WebButton(label: "Clear") { state.clearAll() }
                WebButton(label: "Grid", active: state.showGrid) { state.showGrid.toggle() }
            }
        }
    }

    // MARK: - Trace

    private var trace: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("Trace")
            LazyVGrid(columns: twoCol, spacing: 6) {
                WebButton(label: "Image") { state.loadTraceImagePanel() }
                WebButton(label: state.traceVisible ? "Hide" : "Show",
                          active: state.traceImage != nil && state.traceVisible,
                          disabled: state.traceImage == nil) {
                    state.traceVisible.toggle()
                }
            }
            HStack(spacing: 6) {
                Text("Dim").font(.system(size: 9)).foregroundStyle(Theme.muted)
                Slider(value: $state.traceOpacity, in: 0...1)
                Text("\(Int((state.traceOpacity * 100).rounded()))%")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 32, alignment: .trailing)
            }
            .disabled(state.traceImage == nil)
            .opacity(state.traceImage == nil ? 0.4 : 1)
            LazyVGrid(columns: twoCol, spacing: 6) {
                WebButton(label: "Gray", active: state.traceGrayscale,
                          disabled: state.traceImage == nil) { state.toggleTraceGrayscale() }
                WebButton(label: "Invert", active: state.traceInvert,
                          disabled: state.traceImage == nil) { state.toggleTraceInvert() }
            }
            WebButton(label: "Clear image", disabled: state.traceImage == nil) { state.clearTrace() }
        }
    }

    // MARK: - Files

    private var files: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("Files")
            LazyVGrid(columns: twoCol, spacing: 6) {
                WebButton(label: "New")    { state.newDrawing() }
                WebButton(label: "Load")   { state.open() }
                WebButton(label: "Save")   { state.save() }
                WebButton(label: "Manual") { state.saveManual() }
            }
            WebButton(label: "Export PNG") { state.exportPNG() }
        }
    }
}

// MARK: - Color swatch

private struct ColorSwatch: View {
    let color: PaintColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: color.nsColor))
                .frame(height: 24)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Theme.ink
                                      : (color == .white ? Theme.line : Color.clear),
                                      lineWidth: selected ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .help(color.displayName)
    }
}

// MARK: - Etch pen controls

private struct EtchSection: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader("Etch")
            HStack(spacing: 6) {
                WebButton(label: state.etchPen ? "Pen down" : "Pen up", active: state.etchPen) {
                    state.toggleEtchPen()
                }
                WebButton(label: "Shake") { state.shake() }
            }
            VStack(spacing: 3) {
                EtchNudge(symbol: "chevron.up")    { state.moveEtch(.up) }
                HStack(spacing: 3) {
                    EtchNudge(symbol: "chevron.left")  { state.moveEtch(.left) }
                    EtchNudge(symbol: "scope")         { state.centerEtch() }
                    EtchNudge(symbol: "chevron.right") { state.moveEtch(.right) }
                }
                EtchNudge(symbol: "chevron.down")  { state.moveEtch(.down) }
            }
            .frame(maxWidth: .infinity)
            EtchDial(label: "X",    value: state.etchU) { state.moveEtchTo(u: $0, v: state.etchV) }
            EtchDial(label: "Y",    value: state.etchV) { state.moveEtchTo(u: state.etchU, v: $0) }
            EtchDial(label: "Step", value: state.etchStep, range: 0.002...0.08) { state.etchStep = $0 }
        }
    }
}

private struct EtchNudge: View {
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .frame(width: 30, height: 24)
                .foregroundStyle(Theme.ink)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct EtchDial: View {
    let label: String
    let value: Double
    var range: ClosedRange<Double> = 0...1
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 8)).foregroundStyle(Theme.muted)
                .frame(width: 24, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { onChange($0) }), in: range)
            Text(String(format: "%.2f", value))
                .font(.system(size: 8, design: .monospaced)).foregroundStyle(Theme.muted)
                .frame(width: 26, alignment: .trailing)
        }
    }
}

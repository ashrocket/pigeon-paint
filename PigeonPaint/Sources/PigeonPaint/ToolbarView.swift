import SwiftUI

struct ToolbarView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                // Tools
                VStack(spacing: 2) {
                    ForEach(DrawingTool.allCases, id: \.self) { tool in
                        ToolButton(tool: tool, selected: state.tool == tool) {
                            state.tool = tool
                        }
                    }
                }
                .padding(.vertical, 8)

                Divider()

                // Stroke mode — eraser forces thick
                let isEraser = state.tool == .eraser
                VStack(spacing: 2) {
                    ModeButton(label: "Thick",
                               selected: state.strokeMode == .thick || isEraser) {
                        state.strokeMode = .thick
                    }
                    .help("Thick strokes (14 px)")
                    ModeButton(label: "Thin",
                               selected: state.strokeMode == .thin && !isEraser) {
                        state.strokeMode = .thin
                    }
                    .help("Thin strokes (5 px)")
                }
                .opacity(isEraser ? 0.5 : 1)
                .padding(.vertical, 6)

                Divider()

                // Fill toggle (only applies to rect/ellipse)
                let fillApplicable = state.tool == .rect || state.tool == .ellipse
                ModeButton(label: state.fillEnabled ? "Fill ✓" : "Fill",
                           selected: state.fillEnabled && fillApplicable) {
                    state.fillEnabled.toggle()
                }
                .help("Scribble fill — rect & ellipse only  F")
                .opacity(fillApplicable ? 1 : 0.35)
                .padding(.vertical, 6)

                Divider()

                // Palette — eraser ignores color
                VStack(spacing: 3) {
                    ForEach(PaintColor.allCases, id: \.self) { c in
                        ColorSwatch(color: c, selected: state.color == c && !isEraser) {
                            state.color = c
                        }
                    }
                }
                .opacity(isEraser ? 0.35 : 1)
                .padding(.vertical, 8)

                Divider()

                // Undo / Redo
                HStack(spacing: 6) {
                    Button(action: { state.undo() }) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 12))
                    }
                    .disabled(!state.canUndo)
                    .help("Undo  ⌘Z")

                    Button(action: { state.redo() }) {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 12))
                    }
                    .disabled(!state.canRedo)
                    .help("Redo  ⌘⇧Z")
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 6)

                Divider()

                // Scroll / zoom sensitivity
                VStack(spacing: 3) {
                    Text("Speed")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Slider(value: $state.scrollSensitivity, in: 0.25...4.0)
                        .frame(width: 56)
                        .help("Scroll & zoom sensitivity  (0.25× – 4×)")
                    Text(String(format: "%.2g×", state.scrollSensitivity))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
        }
        .frame(width: 76)
    }
}

// MARK: - Subviews

private struct ToolButton: View {
    let tool: DrawingTool
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: tool.symbolName)
                    .font(.system(size: 14))
                Text(tool.displayName)
                    .font(.system(size: 8))
            }
            .frame(width: 56, height: 36)
            .background(selected ? Color.accentColor.opacity(0.2) : Color.clear)
            .cornerRadius(6)
        }
        .buttonStyle(.borderless)
        .help("\(tool.displayName)  \(tool.shortcutKey)")
    }
}

private struct ModeButton: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .frame(width: 56, height: 22)
                .background(selected ? Color.accentColor.opacity(0.2) : Color.clear)
                .cornerRadius(4)
        }
        .buttonStyle(.borderless)
    }
}

private struct ColorSwatch: View {
    let color: PaintColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(nsColor: color.nsColor))
                .frame(width: 24, height: 24)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(selected ? Color.primary : Color.clear, lineWidth: 2)
                )
                .overlay(
                    color == .white ?
                    AnyView(RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.gray.opacity(0.4), lineWidth: 0.5)) :
                    AnyView(EmptyView())
                )
        }
        .buttonStyle(.borderless)
        .help(color.displayName)
    }
}

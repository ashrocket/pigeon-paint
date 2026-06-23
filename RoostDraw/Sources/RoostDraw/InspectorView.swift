import SwiftUI

// Right-hand inspector — mirrors the web viewer's Stats + Execution Manual panel.
struct InspectorView: View {
    @EnvironmentObject private var state: AppState
    @State private var manualText: String = ""

    private let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("Stats")
                LazyVGrid(columns: cols, spacing: 8) {
                    StatCell(label: "Strokes", value: "\(state.strokeCount)")
                    StatCell(label: "Actions", value: "\(totalActionCount(state.strokes))")
                    StatCell(label: "Tool",    value: state.tool.displayName)
                    StatCell(label: "Mode",    value: state.strokeMode == .thick ? "Thick" : "Thin")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionHeader("Execution Manual")
                    Spacer()
                    Button("Refresh") { refresh(force: true) }
                        .font(.system(size: 10))
                        .controlSize(.small)
                }
                ScrollView {
                    Text(manualText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(Theme.panel2)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .frame(maxHeight: .infinity)
            }
        }
        .padding(12)
        .frame(width: 280)
        .background(Theme.panel)
        .onAppear { refresh(force: true) }
        .onChange(of: state.strokes.count) { _, _ in refresh(force: false) }
        .onChange(of: state.title)         { _, _ in refresh(force: false) }
    }

    // Mirror the web's >160-stroke guard: skip auto-refresh on big drawings.
    private func refresh(force: Bool) {
        if !force && state.strokes.count > 160 { return }
        manualText = executionManualMarkdown(strokes: state.strokes, title: state.title)
    }
}

private struct StatCell: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Theme.panel2)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

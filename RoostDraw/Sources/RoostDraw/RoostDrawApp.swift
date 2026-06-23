import SwiftUI

// RoostDrawApp is the SwiftUI App — entry called from main.swift.
// (Not annotated @main so main.swift can intercept --selftest.)
struct RoostDrawApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            DocumentWindowContent(state: state, delegate: delegate)
        }
        .commands {
            // File — replace default New so Cmd+N doesn't open a second window
            CommandGroup(replacing: .newItem) {
                Button("New")       { state.newDrawing() } .keyboardShortcut("n")
                Button("Open…")     { state.open() }       .keyboardShortcut("o")
                Divider()
                Button("Save")      { state.save() }       .keyboardShortcut("s")
                Button("Save As…")  { state.saveAs() }     .keyboardShortcut("S")
                Divider()
                Button("Export PNG…") { state.exportPNG() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            // Edit
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { state.undo() }
                    .keyboardShortcut("z")
                    .disabled(!state.canUndo)
                Button("Redo") { state.redo() }
                    .keyboardShortcut("Z")
                    .disabled(!state.canRedo)
                Divider()
                Button("Clear Canvas") { state.clearAll() }
            }
        }
    }
}

// MARK: - Window wrapper (applies proxy icon only when a file is open)

private struct DocumentWindowContent: View {
    @ObservedObject var state: AppState
    var delegate: AppDelegate

    var body: some View {
        let base = ContentView()
            .environmentObject(state)
            .frame(minWidth: 1060, minHeight: 620)
            .navigationTitle(state.windowTitle)
            .onAppear { delegate.state = state }
        if let url = state.currentURL {
            base.navigationDocument(url)
        } else {
            base
        }
    }
}

// MARK: - Root layout — left toolbar | center (title + canvas) | right inspector (mirrors the web)

struct ContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            ToolbarView()
            Divider()
            VStack(spacing: 0) {
                CenterTitleBar()
                Divider()
                DrawingCanvasView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            InspectorView()
        }
        .background(Theme.bg)
        .ignoresSafeArea(edges: .bottom)
        .preferredColorScheme(.light)   // web tool is always light; keeps text dark on the light panels
    }
}

// MARK: - Center title bar (editable drawing title, above the canvas)

private struct CenterTitleBar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 10) {
            TextField("Drawing title", text: $state.title)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
            Spacer()
            if state.isDirty {
                Text("unsaved").font(.system(size: 10)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 4) {
                Button("−") { state.viewport.applyZoom(factor: 0.8) }
                Button("\(Int((state.viewport.scale * 100).rounded()))%") { state.viewport.resetZoom() }
                    .frame(minWidth: 48)
                Button("+") { state.viewport.applyZoom(factor: 1.25) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.panel)
    }
}

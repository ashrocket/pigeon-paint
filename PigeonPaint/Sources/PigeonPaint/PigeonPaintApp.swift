import SwiftUI

// PigeonPaintApp is the SwiftUI App — entry called from main.swift.
// (Not annotated @main so main.swift can intercept --selftest.)
struct PigeonPaintApp: App {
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
            .frame(minWidth: 780, minHeight: 560)
            .navigationTitle(state.windowTitle)
            .onAppear { delegate.state = state }
        if let url = state.currentURL {
            base.navigationDocument(url)
        } else {
            base
        }
    }
}

// MARK: - Root layout

struct ContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            ToolbarView()
                .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            DrawingCanvasView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}

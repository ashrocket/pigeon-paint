import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var state: AppState?

    /// Intercept quit (Cmd+Q) and window close to prompt for unsaved changes.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let state, state.isDirty else { return .terminateNow }
        let count = state.strokes.count
        let alert = NSAlert()
        alert.messageText = "Save drawing before quitting?"
        alert.informativeText = "\(count) stroke\(count == 1 ? "" : "s") will be lost."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:   // Save
            state.save()
            // If save was cancelled (e.g. user dismissed Save As panel), stay open
            return state.isDirty ? .terminateCancel : .terminateNow
        case .alertSecondButtonReturn:  // Don't Save
            return .terminateNow
        default:                        // Cancel
            return .terminateCancel
        }
    }

    /// Quit when the main window is closed (standard drawing app behavior).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

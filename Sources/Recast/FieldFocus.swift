import AppKit

/// Lets go of the text field being edited in the main window. By itself, macOS keeps a field focused and highlighted
/// until another control takes the keyboard, which switches, buttons and blank space never do.
@MainActor
enum FieldFocus {
    /// From now on, a click anywhere outside the field ends editing. What was typed is taken over before the click
    /// arrives, so a stepper or button clicked next works with it.
    static func endOnClickOutside() {
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated {
                if let window = event.window, let field = editedField(in: window),
                   !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
                    window.makeFirstResponder(nil)
                }
            }
            return event
        }
    }

    /// Ends editing in the main window, if a field is being edited there.
    static func end() {
        for window in NSApp.windows where editedField(in: window) != nil { window.makeFirstResponder(nil) }
    }

    /// While a field is edited, the keyboard goes to the window's shared text editor, whose delegate is the field.
    private static func editedField(in window: NSWindow) -> NSView? {
        guard window.identifier?.rawValue == "main", let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else { return nil }
        return editor.delegate as? NSView
    }
}

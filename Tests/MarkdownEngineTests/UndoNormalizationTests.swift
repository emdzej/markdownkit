#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngineCore

@MainActor
struct UndoNormalizationTests {
    @Test func undoAndRedoSyncCanonicallyEquivalentSpellings() throws {
        _ = NSApplication.shared
        let composed = "\u{E9}"
        let decomposed = "e\u{301}"
        var source = decomposed
        let coordinator = NativeTextViewCoordinator(
            text: Binding(get: { source }, set: { source = $0 }),
            fontName: "SF Pro Text", fontSize: 14, onLinkClick: nil
        )
        let view = NativeTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.allowsUndo = true
        view.string = decomposed
        coordinator.textView = view
        coordinator.subscribeToUndoNotifications()
        let manager = try #require(view.undoManager)

        // AppKit can edit storage directly without a textDidChange callback.
        view.textStorage?.mutableString.setString(composed)
        NotificationCenter.default.post(name: .NSUndoManagerDidUndoChange, object: manager)
        #expect(source.utf8.elementsEqual(composed.utf8))

        view.textStorage?.mutableString.setString(decomposed)
        NotificationCenter.default.post(name: .NSUndoManagerDidRedoChange, object: manager)
        #expect(source.utf8.elementsEqual(decomposed.utf8))
    }
}
#endif

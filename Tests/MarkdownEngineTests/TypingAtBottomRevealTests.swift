#if os(macOS)
import AppKit
import Testing
@testable import MarkdownEngineCore

/// Records what the coordinator's `textDidChange` tail does to the frame, nothing else.
@MainActor
private final class ResizeDelegate: NSObject, NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NativeTextView, let sv = tv.enclosingScrollView else { return }
        tv.recalcOverscroll(for: sv, debugTag: "textDidChange")
        (sv as? ClampedScrollView)?.clampToInsets()
        tv.revealInsertionPointAfterEdit()
    }
}

@MainActor
@Suite("Typing at the bottom keeps the caret visible")
struct TypingAtBottomRevealTests {
    private func caretMaxY(_ tv: NativeTextView) -> CGFloat? {
        guard let tlm = tv.textLayoutManager else { return nil }
        var maxY: CGFloat?
        tlm.ensureLayout(for: tlm.documentRange)
        tlm.enumerateTextSegments(in: NSTextRange(location: tlm.documentRange.endLocation), type: .standard, options: [.upstreamAffinity]) { _, rect, _, _ in
            maxY = rect.maxY; return false
        }
        return maxY.map { $0 + tv.textContainerInset.height + tv.frame.origin.y }
    }

    @Test func returnAtTheEndScrollsTheNewLineIntoView() {
        let viewport = CGSize(width: 600, height: 400)
        let scrollView = ClampedScrollView(frame: CGRect(origin: .zero, size: viewport))
        let textView = NativeTextView(frame: .zero)
        let delegate = ResizeDelegate()
        textView.delegate = delegate
        textView.autoresizingMask = []
        let container = NativeTextViewContainer(frame: CGRect(origin: .zero, size: viewport))
        container.autoresizingMask = [.width]
        container.textView = textView
        textView.frame = CGRect(x: 0, y: 0, width: viewport.width, height: 0)
        container.addSubview(textView)
        scrollView.documentView = container
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: viewport), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = scrollView

        textView.string = (1...40).map { "Line \($0)" }.joined(separator: "\n")
        textView.recalcOverscroll(for: scrollView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: max(0, container.frame.height - viewport.height)))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        var worst: CGFloat = 0
        for i in 0..<30 {
            textView.insertText("\nNew \(i)", replacementRange: textView.selectedRange())
            let visibleBottom = scrollView.contentView.bounds.maxY
            if let y = caretMaxY(textView) { worst = max(worst, y - visibleBottom) }
        }
        #expect(worst <= 0.5, "caret ended \(worst)pt below the visible area")
    }
}
#endif

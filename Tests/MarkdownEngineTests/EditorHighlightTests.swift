import Foundation
import Testing
@testable import MarkdownEngineCore

#if os(macOS)
import AppKit

@Suite("Editor highlights")
struct EditorHighlightMovementTests {
    private func h(_ loc: Int, _ len: Int) -> EditorHighlight {
        EditorHighlight(id: "a", range: NSRange(location: loc, length: len), color: .yellow)
    }

    @Test func insertBeforeShifts() {
        #expect(h(10, 5).moved(forEditAt: 2, oldLength: 0, newLength: 3)?.range == NSRange(location: 13, length: 5))
    }

    @Test func insertAfterLeavesAlone() {
        #expect(h(10, 5).moved(forEditAt: 20, oldLength: 0, newLength: 3)?.range == NSRange(location: 10, length: 5))
    }

    @Test func typingInsideGrows() {
        #expect(h(10, 5).moved(forEditAt: 12, oldLength: 0, newLength: 2)?.range == NSRange(location: 10, length: 7))
    }

    @Test func typingAtEitherEdgeStaysOutside() {
        #expect(h(10, 5).moved(forEditAt: 15, oldLength: 0, newLength: 2)?.range == NSRange(location: 10, length: 5))
        #expect(h(10, 5).moved(forEditAt: 10, oldLength: 0, newLength: 2)?.range == NSRange(location: 12, length: 5))
    }

    @Test func deletingInsideShrinksAndDeletingAllRemoves() {
        #expect(h(10, 5).moved(forEditAt: 11, oldLength: 2, newLength: 0)?.range == NSRange(location: 10, length: 3))
        #expect(h(10, 5).moved(forEditAt: 8, oldLength: 10, newLength: 0) == nil)
    }

    @Test func deletingTheStartKeepsTheRest() {
        #expect(h(10, 5).moved(forEditAt: 8, oldLength: 4, newLength: 0)?.range == NSRange(location: 8, length: 3))
    }
}

@MainActor
@Suite("Editor highlights are drawn")
struct EditorHighlightDrawingTests {
    @Test func highlightPaintsBehindTheText() throws {
        let viewport = CGSize(width: 500, height: 200)
        let scrollView = ClampedScrollView(frame: CGRect(origin: .zero, size: viewport))
        let textView = NativeTextView(frame: .zero)
        textView.autoresizingMask = []
        let container = NativeTextViewContainer(frame: CGRect(origin: .zero, size: viewport))
        container.autoresizingMask = [.width]
        container.textView = textView
        textView.frame = CGRect(x: 0, y: 0, width: viewport.width, height: 0)
        container.addSubview(textView)
        scrollView.documentView = container
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: viewport), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = scrollView
        let layoutDelegate = MarkdownLayoutManagerDelegate()
        let tlm = try #require(textView.textLayoutManager)
        tlm.delegate = layoutDelegate
        textView.layoutBridge = LayoutBridge(tlm)
        defer { withExtendedLifetime(layoutDelegate) {} }
        textView.string = "Plain words here and a marked passage that wraps."
        textView.recalcOverscroll(for: scrollView)
        tlm.ensureLayout(for: tlm.documentRange)
        tlm.textViewportLayoutController.layoutViewport()

        func magentaPixels() throws -> Int {
            textView.layoutSubtreeIfNeeded()
            scrollView.layoutSubtreeIfNeeded()
            let rep = try #require(scrollView.bitmapImageRepForCachingDisplay(in: scrollView.bounds))
            scrollView.cacheDisplay(in: scrollView.bounds, to: rep)
            var n = 0
            for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.redComponent + c.blueComponent - 2 * c.greenComponent > 1.0 { n += 1 }
            } }
            return n
        }
        #expect(try magentaPixels() == 0)
        let range = (textView.string as NSString).range(of: "marked passage")
        textView.highlights = [EditorHighlight(id: "h", range: range, color: NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))]
        #expect(try magentaPixels() > 200)
        textView.highlights = []
        #expect(try magentaPixels() == 0)
    }
}

@MainActor
@Suite("Editor highlights follow typing")
struct EditorHighlightTrackingTests {
    @Test func highlightsStayOnTheirTextWhileTyping() {
        let textView = NativeTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        textView.string = "alpha beta gamma"
        let range = (textView.string as NSString).range(of: "beta")
        textView.highlights = [EditorHighlight(id: "h", range: range, color: .yellow)]
        var shifts = 0
        textView.onHighlightsShifted = { shifts += 1 }

        textView.insertText("NEW ", replacementRange: NSRange(location: 0, length: 0))
        let after = textView.highlights[0].range
        #expect((textView.string as NSString).substring(with: after) == "beta")
        #expect(shifts >= 1)

        textView.insertText("X", replacementRange: NSRange(location: after.location + 2, length: 0))
        #expect((textView.string as NSString).substring(with: textView.highlights[0].range) == "beXta")
    }
}
#endif

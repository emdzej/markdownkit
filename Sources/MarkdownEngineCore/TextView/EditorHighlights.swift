//
//  EditorHighlights.swift
//  MarkdownEngine
//
//  Colored highlights an embedder paints behind ranges of the text without changing it (annotations kept
//  outside the file). The engine draws them, keeps them on their text while the user types, and reports
//  clicks; the embedder owns what they mean.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation

public struct EditorHighlight: Identifiable {
    public let id: String
    /// UTF-16 range in the markdown source.
    public var range: NSRange
    /// Drawn as is, so pick one with some transparency: the text stays readable through it.
    public var color: PlatformColor

    public init(id: String, range: NSRange, color: PlatformColor) {
        self.id = id
        self.range = range
        self.color = color
    }
}

extension EditorHighlight {
    /// Where this highlight is after `edit` replaced `oldLength` characters at `edit.location` with
    /// `edit.length` new ones. Typing inside grows it, typing right at either end stays outside it, and
    /// nil means the edit swallowed it.
    func moved(forEditAt location: Int, oldLength: Int, newLength: Int) -> EditorHighlight? {
        let delta = newLength - oldLength
        let oldEnd = location + oldLength
        func map(_ p: Int, isStart: Bool) -> Int {
            if p < location || (p == location && !isStart && oldLength == 0) { return p }
            if p == location && isStart { return oldLength == 0 ? p + delta : p }
            if p >= oldEnd { return p + delta }
            return location + (isStart ? newLength : 0)   // inside the replaced text: snap to its edge
        }
        var copy = self
        let start = map(range.location, isStart: true)
        let end = map(NSMaxRange(range), isStart: false)
        guard end > start else { return nil }
        copy.range = NSRange(location: start, length: end - start)
        return copy
    }
}

extension Array where Element == EditorHighlight {
    /// The highlight under character `index`.
    func highlight(at index: Int) -> EditorHighlight? {
        last { NSLocationInRange(index, $0.range) }
    }

    /// Ranges that need redrawing when going from `old` to `self`: whatever was added, removed or changed.
    func changedRanges(from old: [EditorHighlight]) -> [NSRange] {
        func same(_ a: EditorHighlight, _ b: EditorHighlight) -> Bool {
            a.id == b.id && a.range == b.range && a.color == b.color
        }
        var out: [NSRange] = []
        for h in self where !old.contains(where: { same($0, h) }) { out.append(h.range) }
        for h in old where !contains(where: { same($0, h) }) { out.append(h.range) }
        return out
    }

    func moved(forEditAt location: Int, oldLength: Int, newLength: Int) -> [EditorHighlight] {
        compactMap { $0.moved(forEditAt: location, oldLength: oldLength, newLength: newLength) }
    }
}

/// Keeps a view's highlights on their text while the storage is edited. `editedRange` covers whole
/// paragraphs, so the real change is found by comparing with a snapshot of the text before.
final class HighlightTracker: NSObject {
    /// (location, replaced length, new length) of each character edit.
    var onEdit: ((Int, Int, Int) -> Void)?
    private weak var storage: NSTextStorage?
    private var snapshot: NSString = ""

    func track(_ newStorage: NSTextStorage?) {
        guard newStorage !== storage else { return }
        if let storage { NotificationCenter.default.removeObserver(self, name: NSTextStorage.didProcessEditingNotification, object: storage) }
        storage = newStorage
        snapshot = NSString(string: newStorage?.string ?? "")
        if let newStorage {
            NotificationCenter.default.addObserver(self, selector: #selector(didProcess(_:)),
                                                   name: NSTextStorage.didProcessEditingNotification, object: newStorage)
        }
    }

    @objc private func didProcess(_ note: Notification) {
        guard let s = note.object as? NSTextStorage, s.editedMask.contains(.editedCharacters) else { return }
        let new = NSString(string: s.string)
        defer { snapshot = new }
        let edited = s.editedRange
        let oldRegion = edited.length - s.changeInLength
        guard oldRegion >= 0, edited.location + oldRegion <= snapshot.length, NSMaxRange(edited) <= new.length else {
            onEdit?(0, snapshot.length, new.length)   // can't tell what changed: treat it as a full replace
            return
        }
        var prefix = 0
        let most = min(oldRegion, edited.length)
        while prefix < most, snapshot.character(at: edited.location + prefix) == new.character(at: edited.location + prefix) { prefix += 1 }
        var suffix = 0
        while suffix < most - prefix,
              snapshot.character(at: edited.location + oldRegion - 1 - suffix) == new.character(at: NSMaxRange(edited) - 1 - suffix) { suffix += 1 }
        let old = oldRegion - prefix - suffix, added = edited.length - prefix - suffix
        guard old > 0 || added > 0 else { return }
        onEdit?(edited.location + prefix, old, added)
    }

    deinit { NotificationCenter.default.removeObserver(self) }
}

// MARK: Selection menu

/// An item the host adds to the menu shown for a text selection (Mac context menu, iOS edit menu).
public struct EditorMenuEntry {
    public var title: String
    public var systemImage: String?
    public var children: [EditorMenuEntry]
    public var action: (() -> Void)?

    public init(title: String, systemImage: String? = nil, children: [EditorMenuEntry] = [], action: (() -> Void)? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.children = children
        self.action = action
    }
}

#if os(macOS)
import AppKit

private final class EntryMenuItem: NSMenuItem {
    var handler: (() -> Void)?
    @objc func run() { handler?() }
}

extension EditorMenuEntry {
    nonisolated func menuItem() -> NSMenuItem {
        let item = EntryMenuItem(title: title, action: children.isEmpty ? #selector(EntryMenuItem.run) : nil, keyEquivalent: "")
        item.target = item
        item.handler = action
        if let systemImage { item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil) }
        if !children.isEmpty {
            let submenu = NSMenu(title: title)
            for child in children { submenu.addItem(child.menuItem()) }
            item.submenu = submenu
        }
        return item
    }
}
#elseif os(iOS)
import UIKit

extension EditorMenuEntry {
    @MainActor func menuElement() -> UIMenuElement {
        let image = systemImage.flatMap { UIImage(systemName: $0) }
        if !children.isEmpty { return UIMenu(title: title, image: image, children: children.map { $0.menuElement() }) }
        return UIAction(title: title, image: image) { [action] _ in action?() }
    }
}
#endif

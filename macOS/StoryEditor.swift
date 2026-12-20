import AppKit
import SwiftUI

struct StoryEditor: View {
    @Binding var text: String
    var writing: FocusState<Bool>.Binding
    var composing: Binding<Bool> = .constant(false)
    var isPrompt = false

    var body: some View {
        StoryInput(text: $text, composing: composing, isPrompt: isPrompt).focused(writing)
    }
}

private struct StoryInput: NSViewRepresentable {
    @Binding var text: String

    let composing: Binding<Bool>
    let isPrompt: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 60))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let editor = Draft(frame: scroll.contentView.bounds)
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.autoresizingMask = [.width]
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.minSize = NSSize(width: 0, height: 60)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 5
        editor.font = .systemFont(ofSize: 15)
        editor.textColor = .labelColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        editor.defaultParagraphStyle = paragraph
        editor.typingAttributes[.paragraphStyle] = paragraph
        editor.placeholder = isPrompt ? "写下视频提示词…" : "写下剧情，或粘贴剧本…"
        editor.setAccessibilityLabel(isPrompt ? "视频提示词" : "剧情")
        editor.setAccessibilityPlaceholderValue(editor.placeholder)
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? Draft else { return }
        editor.model = $text
        editor.composing = composing
        // The IME owns its replacement range until it commits or cancels the candidate.
        if !editor.hasMarkedText(), editor.string != text {
            editor.breakUndoCoalescing()
            editor.history.removeAllActions()
            editor.string = text
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            editor.scrollToBeginningOfDocument(nil)
            editor.refreshLayout()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let editor = nsView.documentView as? Draft else { return nil }
        let width = proposal.width ?? 600
        return CGSize(width: width.isFinite ? width : 600, height: editor.inputHeight)
    }

    private final class Draft: NSTextView {
        var placeholder = ""
        var composing: Binding<Bool>?
        var model: Binding<String>?
        let history = UndoManager()
        override var undoManager: UndoManager? { history }
        private(set) var inputHeight: CGFloat = 60

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard string.isEmpty, !hasMarkedText(), let font else { return }
            let origin = textContainerOrigin
            let point = NSPoint(x: origin.x + (textContainer?.lineFragmentPadding ?? 5), y: origin.y)
            placeholder.draw(
                at: point, withAttributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
        }

        override func didChangeText() {
            super.didChangeText()
            refreshLayout()
            syncInput()
        }

        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            // On cancellation AppKit can clear the mark after calling didChangeText.
            needsDisplay = true
            syncInput()
        }

        override func unmarkText() {
            super.unmarkText()
            syncInput()
        }

        private func syncInput() {
            let marked = hasMarkedText()
            if composing?.wrappedValue != marked { composing?.wrappedValue = marked }
            if !marked && model?.wrappedValue != string { model?.wrappedValue = string }
        }

        override func setFrameSize(_ size: NSSize) {
            let changedWidth = frame.width != size.width
            super.setFrameSize(size)
            if changedWidth { refreshLayout() }
        }

        func refreshLayout() {
            needsDisplay = true
            guard let container = textContainer, let layout = layoutManager else { return }
            // Measure only the visible lines of the existing editor, even for a long paste.
            let visible = NSRect(x: 0, y: 0, width: bounds.width, height: 166)
            layout.ensureLayout(forBoundingRect: visible, in: container)
            let height = min(166, max(60, ceil(layout.usedRect(for: container).maxY)))
            guard height != inputHeight else { return }
            inputHeight = height
            enclosingScrollView?.invalidateIntrinsicContentSize()
        }
    }
}

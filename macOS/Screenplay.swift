import AppKit
import SwiftUI

struct Screenplay: View {
    let text: String

    var body: some View {
        ScriptReader(text: text)
            .frame(maxWidth: 636)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Use just the first line. A story prompt or a paragraph isn't a film title.
    nonisolated static func title(from text: String) -> String? {
        let source = text.drop(while: \.isWhitespace)
        let line = source.prefix(128).prefix { !$0.isNewline }
        guard !line.isEmpty, line.count < 128 else { return nil }
        let (level, content) = heading(String(line))
        let name = inline(content).string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48, name.contains(where: { $0.isLetter || $0.isNumber }) else {
            return nil
        }
        if level > 0 || (name.hasPrefix("《") && name.hasSuffix("》")) { return name }
        guard line.endIndex < source.endIndex, name.count <= 28,
              !name.contains(where: { "，。！？；,.!?;>•".contains($0) }),
              !name.hasPrefix("- "), !name.hasPrefix("“") else { return nil }
        return name
    }

    fileprivate nonisolated static func heading(_ line: String) -> (Int, String) {
        let level = line.prefix { $0 == "#" }.count
        let rest = line.dropFirst(level)
        guard (1...6).contains(level), rest.first?.isWhitespace == true else { return (0, line) }
        return (level, String(rest.drop(while: \.isWhitespace)))
    }

    fileprivate nonisolated static func inline(_ line: String) -> NSAttributedString {
        // Preserve hard breaks, indentation and plain text without invoking Markdown for every line.
        if line.contains(where: { "*_[`~".contains($0) }),
           let result = try? NSAttributedString(
               markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        { return result }
        return NSAttributedString(string: line)
    }
}

/// One continuous document keeps native selection, copying and keyboard navigation across scenes.
private struct ScriptReader: NSViewRepresentable {
    let text: String

    final class Coordinator {
        var source: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = false
            view.textContainerInset = NSSize(width: 18, height: 26)
            view.textContainer?.lineFragmentPadding = 0
            view.setAccessibilityLabel("剧本")
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard context.coordinator.source != text, let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.source = text
        view.textStorage?.setAttributedString(Self.document(text))
        view.scrollToBeginningOfDocument(nil)
    }

    static func document(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var paragraphBreak = false
        var afterTitle = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed != "---", trimmed != "***" else {
                paragraphBreak = true
                continue
            }
            let (level, content) = Screenplay.heading(trimmed)
            let quote = content.hasPrefix("> ")
            let list = ["- ", "* ", "+ "].contains(String(content.prefix(2)))
            let raw: String
            if quote { raw = String(content.dropFirst(2)) }
            else if list { raw = "•  " + content.dropFirst(2) }
            else { raw = level > 0 ? content : String(line) }
            let source = Screenplay.inline(raw)
            let title = level == 1
                || (result.length == 0 && source.string.hasPrefix("《") && source.string.hasSuffix("》"))
            let subtitle = afterTitle && !paragraphBreak && level == 0 && content.hasPrefix("**")
                && content.hasSuffix("**") && content.count <= 80
            let style = NSMutableParagraphStyle()
            style.lineSpacing = level > 0 ? 3 : 6
            style.paragraphSpacingBefore = level > 0 ? 22 : paragraphBreak ? 15 : 5
            style.lineBreakStrategy = .standard
            if quote { style.firstLineHeadIndent = 20 }
            if quote || list { style.headIndent = 20 }

            let size: CGFloat
            if title { size = 23 }
            else if level > 0 { size = level == 2 ? 18 : 16 }
            else { size = subtitle ? 13 : 15 }
            let weight: NSFont.Weight = title || level > 0 ? .semibold : .regular
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            let full = NSRange(location: 0, length: source.length)
            source.enumerateAttribute(.inlinePresentationIntent, in: full) { value, range, _ in
                let flags = InlinePresentationIntent(rawValue: (value as? NSNumber)?.uintValue ?? 0)
                let emphasis = flags.contains(.stronglyEmphasized)
                var font = NSFont.systemFont(ofSize: size, weight: emphasis ? .semibold : weight)
                if flags.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                if flags.contains(.code) { font = .monospacedSystemFont(ofSize: size - 1, weight: .regular) }
                let color: NSColor = subtitle || quote ? .secondaryLabelColor : .labelColor
                let run = (source.string as NSString).substring(with: range)
                result.append(NSAttributedString(string: run, attributes: [
                    .paragraphStyle: style, .font: font, .foregroundColor: color,
                ]))
            }
            afterTitle = title
            paragraphBreak = false
        }
        return result
    }
}

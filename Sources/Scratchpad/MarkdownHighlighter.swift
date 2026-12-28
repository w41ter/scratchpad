import AppKit
import ScratchpadCore

/// Styles Markdown source in the editor. Colors are temporary
/// attributes, while fonts are applied to the text system so they affect layout.
final class MarkdownHighlighter {
    struct FencedBlock {
        let range: NSRange
        let openingMarkerRange: NSRange
        let contentRange: NSRange
        let language: String
        let isClosed: Bool
    }

    static let codeSize: CGFloat = 13.5

    private let theme: EditorTheme
    private let codeHighlighter: CodeHighlighter
    private let bodyFont: NSFont
    private let bodyBoldFont: NSFont
    private let headingFont: NSFont
    private let subheadingFont: NSFont
    private let codeFont: NSFont
    private(set) var fencedRanges: [NSRange] = []

    private let backticks = try! NSRegularExpression(pattern: #"`+"#)
    private let heading = try! NSRegularExpression(pattern: #"^ {0,3}(#{1,6})(?:[ \t]+|$)"#)
    private let headingEnd = try! NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#)
    private let quote = try! NSRegularExpression(pattern: #"^ {0,3}(?:>[ \t]?)+"#)
    private let horizontalRule = try! NSRegularExpression(pattern: #"^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private let listMarker = try! NSRegularExpression(pattern: #"^[ \t]*(?:[-+*]|[0-9]+[.)])[ \t]+(?:\[[ xX]\][ \t]+)?"#)
    private let delimiters = try! NSRegularExpression(pattern: #"\*+|_+|~{2}"#)
    private let link = try! NSRegularExpression(pattern: #"!?\[((?:\\.|[^\[\]\\]|\[(?:\\.|[^\[\]\\])*\])*)\]\((?:\\.|[^()\\]|\((?:\\.|[^()\\])*\))*\)"#)
    private let bareURL = try! NSRegularExpression(pattern: #"https?://[^\s<>()\[\]]+"#)
    private static let fenceStart = try! NSRegularExpression(pattern: #"^ {0,3}(`{3,}|~{3,})"#)

    init(theme: EditorTheme = .solarizedLight, editorLayout: EditorLayout = .defaultValue) {
        self.theme = theme
        codeHighlighter = CodeHighlighter(theme: theme)
        bodyFont = editorLayout.font()
        bodyBoldFont = Self.boldFont(layout: editorLayout)
        headingFont = Self.sourceHeadingFont(level: 1, layout: editorLayout)
        subheadingFont = Self.sourceHeadingFont(level: 3, layout: editorLayout)
        let scale = CGFloat(editorLayout.fontSize) / CGFloat(EditorLayout.defaultValue.fontSize)
        codeFont = NSFont.monospacedSystemFont(ofSize: Self.codeSize * scale, weight: .regular)
    }

    static func boldFont(layout: EditorLayout = .defaultValue) -> NSFont {
        layout.font(weight: .semibold)
    }

    static func sourceHeadingFont(level: Int, layout: EditorLayout = .defaultValue) -> NSFont {
        layout.font(weight: level <= 2 ? .semibold : .medium)
    }

    func apply(to view: NSTextView) {
        guard let layout = view.layoutManager, let storage = view.textStorage else { return }
        let text = view.string as NSString
        let full = NSRange(location: 0, length: text.length)
        for key in [NSAttributedString.Key.foregroundColor, .backgroundColor, .strikethroughStyle, .underlineStyle] {
            layout.removeTemporaryAttribute(key, forCharacterRange: full)
        }
        let blocks = Self.fencedBlocks(in: text)
        fencedRanges = blocks.map(\.range)
        let fonts = NSMutableAttributedString(string: view.string, attributes: [.font: bodyFont])
        var location = 0

        for block in blocks {
            while location < block.range.location {
                location = applyLine(at: location, text: text, layout: layout, fonts: fonts)
            }
            applyCode(block, text: text, layout: layout, fonts: fonts)
            location = NSMaxRange(block.range)
        }
        while location < text.length {
            location = applyLine(at: location, text: text, layout: layout, fonts: fonts)
        }

        // TextKit 1 ignores temporary font attributes when laying out glyphs.
        // Attribute-only storage edits preserve the source and the undo stack.
        storage.beginEditing()
        fonts.enumerateAttribute(.font, in: full) { value, range, _ in
            guard let font = value as? NSFont else { return }
            var changes: [NSRange] = []
            storage.enumerateAttribute(.font, in: range) { previous, part, _ in
                if previous as? NSFont != font { changes.append(part) }
            }
            for part in changes { storage.addAttribute(.font, value: font, range: part) }
        }
        storage.endEditing()
        view.needsDisplay = true
    }

    private func applyCode(_ block: FencedBlock, text: NSString,
                           layout: NSLayoutManager, fonts: NSMutableAttributedString) {
        if block.contentRange.length > 0 {
            fonts.addAttribute(.font, value: codeFont, range: block.contentRange)
            layout.addTemporaryAttribute(.foregroundColor, value: theme.text, forCharacterRange: block.contentRange)
            for token in codeHighlighter.tokens(in: text as String, range: block.contentRange, language: block.language) {
                layout.addTemporaryAttribute(.foregroundColor, value: token.color, forCharacterRange: token.range)
            }
        }
        let opening = text.lineRange(for: NSRange(location: block.range.location, length: 0))
        var fenceLines = [opening]
        if block.isClosed {
            fenceLines.append(text.lineRange(for: NSRange(location: NSMaxRange(block.range) - 1, length: 0)))
        }
        for line in fenceLines {
            fonts.addAttribute(.font, value: codeFont, range: line)
            var end = 0
            text.getLineStart(nil, end: nil, contentsEnd: &end, for: line)
            styleMarker(NSRange(location: line.location, length: end - line.location),
                        color: theme.cyan, layout: layout)
        }
    }

    private func applyLine(at location: Int, text: NSString,
                           layout: NSLayoutManager, fonts: NSMutableAttributedString) -> Int {
        var end = 0
        var contentEnd = 0
        text.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: location, length: 0))
        let range = NSRange(location: location, length: contentEnd - location)
        let line = text.substring(with: range)
        let local = NSRange(location: 0, length: range.length)
        var body = local
        var baseFont = bodyFont

        func marker(_ range: NSRange, color: NSColor) {
            styleMarker(range.offset(by: location), color: color, layout: layout)
        }

        if horizontalRule.firstMatch(in: line, range: local) != nil {
            marker(local, color: theme.muted)
            return end
        }

        if let match = heading.firstMatch(in: line, range: local) {
            let level = match.range(at: 1).length
            let start = NSMaxRange(match.range)
            var finish = local.length
            if let closing = headingEnd.firstMatch(in: line, range: NSRange(location: start, length: finish - start)) {
                finish = closing.range.location
                marker(closing.range, color: theme.muted)
            }
            marker(match.range, color: theme.muted)
            body = NSRange(location: start, length: finish - start)
            baseFont = level <= 2 ? headingFont : subheadingFont
            if body.length > 0 {
                fonts.addAttribute(.font, value: baseFont, range: body.offset(by: location))
                layout.addTemporaryAttribute(.foregroundColor, value: theme.markdownColor(.heading), forCharacterRange: body.offset(by: location))
            }
        } else if let match = quote.firstMatch(in: line, range: local) {
            body = NSRange(location: NSMaxRange(match.range), length: local.length - match.range.length)
            marker(match.range, color: theme.blue)
            if body.length > 0 {
                layout.addTemporaryAttribute(.foregroundColor, value: theme.markdownColor(.quote), forCharacterRange: body.offset(by: location))
            }
        } else if let match = listMarker.firstMatch(in: line, range: local) {
            layout.addTemporaryAttribute(.foregroundColor, value: theme.blue, forCharacterRange: match.range.offset(by: location))
            body.location = NSMaxRange(match.range)
            body.length -= match.range.length
        }

        if body.length > 0 {
            applyInline(in: line, body: body, offset: location, baseFont: baseFont,
                        layout: layout, fonts: fonts)
        }
        return end
    }

    private func applyInline(in line: String, body: NSRange, offset: Int, baseFont: NSFont,
                             layout: NSLayoutManager, fonts: NSMutableAttributedString) {
        let source = line as NSString
        let code = codeSpans(in: line, body: body)
        let links = link.matches(in: line, range: body).filter { match in
            !source.isEscaped(at: match.range.location)
                && !code.contains { NSLocationInRange(match.range.location, NSUnionRange($0.opening, $0.closing)) }
        }
        let destinations = links.map { match in
            NSRange(location: NSMaxRange(match.range(at: 1)), length: NSMaxRange(match.range) - NSMaxRange(match.range(at: 1)))
        }
        let codeRanges = code.map { NSUnionRange($0.opening, $0.closing) }
        let protected = codeRanges + destinations

        func color(_ color: NSColor, _ range: NSRange) {
            guard range.length > 0 else { return }
            layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range.offset(by: offset))
        }
        func marker(_ range: NSRange, _ color: NSColor) {
            styleMarker(range.offset(by: offset), color: color, layout: layout)
        }
        func underline(_ range: NSRange) {
            guard range.length > 0 else { return }
            layout.addTemporaryAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                                         forCharacterRange: range.offset(by: offset))
        }

        let spans = emphasisSpans(in: line, body: body, ignoring: protected)
        // The scanner closes inner spans first. Apply outer styles first so an
        // inner span can inherit the heading size and combine weight and italics.
        for span in spans.reversed() {
            let range = span.content.offset(by: offset)
            if span.character == 0x7e {
                layout.addTemporaryAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, forCharacterRange: range)
                color(theme.secondary, span.content)
                continue
            }
            var runs: [(NSFont, NSRange)] = []
            fonts.enumerateAttribute(.font, in: range) { value, part, _ in
                runs.append((value as? NSFont ?? baseFont, part))
            }
            let trait: NSFontTraitMask = span.opening.length == 2 ? .boldFontMask : .italicFontMask
            for (font, part) in runs {
                let styled = font == bodyFont && trait == .boldFontMask
                    ? bodyBoldFont : NSFontManager.shared.convert(font, toHaveTrait: trait)
                fonts.addAttribute(.font, value: styled, range: part)
            }
            color(theme.markdownColor(trait == .boldFontMask ? .bold : .italic), span.content)
        }

        for match in links {
            let label = match.range(at: 1)
            guard label.length > 0 else { continue }
            color(theme.markdownColor(.link), label)
            underline(label)
            marker(NSRange(location: match.range.location, length: label.location - match.range.location), theme.muted)
        }
        for suffix in destinations { marker(suffix, theme.muted) }
        for span in spans {
            marker(span.opening, theme.muted)
            marker(span.closing, theme.muted)
        }

        let occupied = codeRanges + links.map(\.range)
        for match in bareURL.matches(in: line, range: body)
        where !occupied.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
            var range = match.range
            while range.length > 0, ".,;:!?".utf16.contains(source.character(at: NSMaxRange(range) - 1)) {
                range.length -= 1
            }
            color(theme.markdownColor(.link), range)
            underline(range)
        }

        for span in code where !destinations.contains(where: {
            NSIntersectionRange($0, NSUnionRange(span.opening, span.closing)).length > 0
        }) {
            let content = NSRange(location: NSMaxRange(span.opening), length: span.closing.location - NSMaxRange(span.opening))
            let inlineColor = theme.markdownColor(.inlineCode)
            color(inlineColor, content)
            layout.addTemporaryAttribute(.backgroundColor, value: theme.codeBackground, forCharacterRange: content.offset(by: offset))
            fonts.addAttribute(.font, value: codeFont, range: content.offset(by: offset))
            marker(span.opening, inlineColor)
            marker(span.closing, inlineColor)
        }
    }

    private func codeSpans(in line: String, body: NSRange) -> [(opening: NSRange, closing: NSRange)] {
        let source = line as NSString
        let ticks = backticks.matches(in: line, range: body).map(\.range)
        var nextByLength: [Int: Int] = [:]
        var closingIndices: [Int: Int] = [:]
        for index in ticks.indices.reversed() {
            closingIndices[index] = nextByLength[ticks[index].length]
            nextByLength[ticks[index].length] = index
        }
        var spans: [(NSRange, NSRange)] = []
        var index = 0
        while index < ticks.count {
            var opening = ticks[index]
            if source.isEscaped(at: opening.location) {
                opening.location += 1
                opening.length -= 1
            }
            let closing: Int?
            if opening.length == ticks[index].length {
                closing = closingIndices[index]
            } else {
                closing = ticks.indices.dropFirst(index + 1).first { ticks[$0].length == opening.length }
            }
            if opening.length > 0, let closing {
                spans.append((opening, ticks[closing]))
                index = closing + 1
            } else {
                index += 1
            }
        }
        return spans
    }

    private struct EmphasisSpan {
        let character: UInt16
        let opening: NSRange
        let closing: NSRange

        var content: NSRange {
            NSRange(location: NSMaxRange(opening), length: closing.location - NSMaxRange(opening))
        }
    }

    private func emphasisSpans(in line: String, body: NSRange, ignoring protected: [NSRange]) -> [EmphasisSpan] {
        let source = line as NSString
        var openers: [(UInt16, NSRange)] = []
        var spans: [EmphasisSpan] = []
        for match in delimiters.matches(in: line, range: body) {
            var range = match.range
            guard !source.isEscaped(at: range.location),
                  !protected.contains(where: { NSIntersectionRange($0, range).length > 0 }) else { continue }

            let character = source.character(at: range.location)
            let before = source.boundary(at: range.location - 1)
            let after = source.boundary(at: NSMaxRange(range))
            let leftFlanking = !after.space && (!after.punctuation || before.space || before.punctuation)
            let rightFlanking = !before.space && (!before.punctuation || after.space || after.punctuation)
            let canOpen = leftFlanking && (character != 0x5f || !rightFlanking || before.punctuation)
            let canClose = rightFlanking && (character != 0x5f || !leftFlanking || after.punctuation)

            while canClose, range.length > 0,
                  let index = openers.lastIndex(where: { $0.0 == character }),
                  NSMaxRange(openers[index].1) < range.location {
                let opener = openers[index].1
                let count = min(2, opener.length, range.length)
                openers.removeSubrange(index..<openers.count)
                if opener.length > count {
                    openers.append((character, NSRange(location: opener.location, length: opener.length - count)))
                }
                spans.append(EmphasisSpan(
                    character: character,
                    opening: NSRange(location: NSMaxRange(opener) - count, length: count),
                    closing: NSRange(location: range.location, length: count)
                ))
                range.location += count
                range.length -= count
            }

            if canOpen && range.length > 0 { openers.append((character, range)) }
        }
        return spans
    }

    private func styleMarker(_ range: NSRange, color: NSColor, layout: NSLayoutManager) {
        guard range.length > 0 else { return }
        layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
    }

    // MARK: - Fenced block helpers

    static func containsFencedCode(at location: Int, in text: NSString, from start: Int = 0,
                                   indentation: Int = 0) -> Bool {
        fencedBlocks(in: text, from: start, through: location, indentation: indentation)
            .contains { NSLocationInRange(location, $0.range) }
    }

    static func mermaidBlock(in text: NSString, at cursor: Int) -> FencedBlock? {
        guard (0...text.length).contains(cursor),
              text.range(of: "mermaid", options: .caseInsensitive).location != NSNotFound else { return nil }
        let blocks = fencedBlocks(in: text, through: cursor, finishEnclosingBlock: true)
        guard let block = blocks.last, block.language == "mermaid" else { return nil }
        let atBlockEnd = cursor == text.length && cursor == NSMaxRange(block.range)
            && (!block.isClosed || text.lineRange(for: NSRange(location: cursor, length: 0)).location < cursor)
        guard NSLocationInRange(cursor, block.range) || atBlockEnd else { return nil }
        return block
    }

    private static func fencedBlocks(in text: NSString, from start: Int = 0, through limit: Int = Int.max,
                                     indentation: Int = 0, finishEnclosingBlock: Bool = false) -> [FencedBlock] {
        var result: [FencedBlock] = []
        var opening: (location: Int, marker: NSRange, contentStart: Int, character: Character, count: Int, language: String)?
        let indent = "^ {\(indentation),\(indentation + 3)}"
        let fenceStart = indentation == 0 ? Self.fenceStart : try! NSRegularExpression(pattern: indent + #"(`{3,}|~{3,})"#)
        var location = start
        while location < text.length, location <= limit || (finishEnclosingBlock && opening != nil) {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: lineRange).trimmingCharacters(in: .newlines)
            let full = NSRange(location: 0, length: (line as NSString).length)
            if let start = opening {
                if let match = fenceStart.firstMatch(in: line, range: full) {
                    let marker = (line as NSString).substring(with: match.range(at: 1))
                    let suffix = (line as NSString).substring(from: NSMaxRange(match.range))
                    guard marker.first == start.character, marker.count >= start.count,
                          suffix.trimmingCharacters(in: .whitespaces).isEmpty else {
                        location = NSMaxRange(lineRange)
                        continue
                    }
                    result.append(FencedBlock(
                        range: NSRange(location: start.location, length: NSMaxRange(lineRange) - start.location),
                        openingMarkerRange: start.marker,
                        contentRange: NSRange(location: start.contentStart, length: lineRange.location - start.contentStart),
                        language: start.language, isClosed: true
                    ))
                    opening = nil
                }
            } else if let match = fenceStart.firstMatch(in: line, range: full) {
                let markerRange = match.range(at: 1)
                let marker = (line as NSString).substring(with: markerRange)
                let suffix = (line as NSString).substring(from: NSMaxRange(match.range))
                guard marker.first != "`" || !suffix.contains("`") else {
                    location = NSMaxRange(lineRange)
                    continue
                }
                let info = suffix.split(whereSeparator: \.isWhitespace).first ?? ""
                let markerInText = NSRange(location: lineRange.location + markerRange.location, length: markerRange.length)
                opening = (lineRange.location, markerInText, NSMaxRange(lineRange), marker.first!, marker.count, info.lowercased())
            }
            location = NSMaxRange(lineRange)
        }
        if let start = opening {
            result.append(FencedBlock(
                range: NSRange(location: start.location, length: location - start.location),
                openingMarkerRange: start.marker,
                contentRange: NSRange(location: start.contentStart, length: location - start.contentStart),
                language: start.language, isClosed: false
            ))
        }
        return result
    }
}

private extension NSRange {
    func offset(by value: Int) -> NSRange { NSRange(location: location + value, length: length) }
}

private extension NSString {
    func isEscaped(at location: Int) -> Bool {
        var start = location
        while start > 0, character(at: start - 1) == 0x5c { start -= 1 }
        return (location - start) % 2 == 1
    }

    func boundary(at location: Int) -> (space: Bool, punctuation: Bool) {
        guard (0..<length).contains(location) else { return (true, false) }
        guard let scalar = UnicodeScalar(character(at: location)) else { return (false, false) }
        return (CharacterSet.whitespacesAndNewlines.contains(scalar),
                CharacterSet.punctuationCharacters.contains(scalar) || CharacterSet.symbols.contains(scalar))
    }
}

import Foundation

struct MarkdownListEdit {
    typealias Change = (range: NSRange, text: String)

    struct Relocation {
        let source: NSRange
        let destination: Int
        let changes: [Change]
        let leadingNewline: String
    }

    let replacements: [Change]
    let cursor: Int
    let relocation: Relocation?

    private init(replacements: [Change], cursor: Int, relocation: Relocation? = nil) {
        self.replacements = replacements
        self.cursor = cursor
        self.relocation = relocation
    }

    private struct Line {
        let range: NSRange
        let contents: NSRange
        let indentWidth: Int
        let indentLength: Int
        let isBlank: Bool

        init(in text: NSString, at location: Int) {
            range = text.lineRange(for: NSRange(location: location, length: 0))
            var end = 0
            text.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: range.location, length: 0))
            contents = NSRange(location: range.location, length: end - range.location)
            let body = text.substring(with: contents)
            indentWidth = MarkdownListEdit.indentWidth(body)
            indentLength = body.prefix { $0 == " " || $0 == "\t" }.utf16.count
            isBlank = body.trimmingCharacters(in: .whitespaces).isEmpty
        }

        var ending: NSRange {
            NSRange(location: NSMaxRange(contents), length: NSMaxRange(range) - NSMaxRange(contents))
        }
    }

    private struct Item {
        let line: Line
        let indent: String
        let marker: String
        let number: Int?
        let markerRange: NSRange
        let padding: String
        let prefixEnd: Int
        let isTask: Bool

        var indentWidth: Int { line.indentWidth }
        var contentIndent: Int { contentIndent(with: indentWidth, markerLength: markerRange.length - indent.utf16.count) }

        func contentIndent(with width: Int, markerLength: Int) -> Int {
            let markerEnd = width + markerLength
            let spaces = MarkdownListEdit.indentWidth(padding, startingAt: markerEnd)
            return markerEnd + ((1...4).contains(spaces) ? spaces : 1)
        }

        func isEmpty(in text: NSString) -> Bool {
            let body = NSRange(location: prefixEnd, length: NSMaxRange(line.contents) - prefixEnd)
            return text.substring(with: body).trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private struct Section {
        let children: [Line]
        let next: Line?
        let end: Int
    }

    private static let maximumNumber = 999_999_999
    private static let marker = try! NSRegularExpression(pattern: #"^([ \t]*)(?:([0-9]{1,9})([.)])|([-+*]))([ \t]+|$)"#)
    private static let task = try! NSRegularExpression(pattern: #"\[[ xX]\](?:[ \t]+|$)"#)

    static func forReturn(in text: NSString, at cursor: Int) -> Self? {
        guard let item = editableItem(in: text, at: cursor), cursor >= item.prefixEnd else { return nil }
        let section = section(of: item, in: text)
        let next = sibling(of: item, on: section.next, in: text)
        let startsList = item.number != nil && item.padding.isEmpty
            && previousPeer(of: item, in: text)?.marker != item.marker && parent(of: item, in: text) == nil
        if item.isEmpty(in: text), section.children.isEmpty, next == nil, !startsList {
            let start = item.line.contents.location
            var replacement = ""
            if item.number != nil, !item.isTask {
                var ending = item.line.ending
                if ending.length == 0, start > 0 {
                    ending = Line(in: text, at: start - 1).ending
                }
                replacement = ending.length == 0 ? "\n" : text.substring(with: ending)
            }
            return Self(replacements: [(item.line.contents, replacement)], cursor: start + replacement.utf16.count)
        }

        guard item.number != maximumNumber else { return nil }
        let ending = item.line.ending
        let newline = ending.length == 0 ? "\n" : text.substring(with: ending)
        let nextNumber = item.number.map { String($0 + 1) } ?? ""
        let prefix = newline + item.indent + nextNumber + item.marker + (item.isTask ? " [ ] " : " ")
        let insert: Change = (NSRange(location: cursor, length: 0), prefix)
        let changes = [insert] + renumber(after: item, next: next, by: 1, in: text)
        return Self(replacements: changes, cursor: cursor + prefix.utf16.count)
    }

    static func forDeletion(in text: NSString, selection: NSRange, backward: Bool) -> Self? {
        guard let item = editableItem(in: text, at: selection.location), let number = item.number,
              item.isEmpty(in: text) else { return nil }
        if selection.length == 0 {
            guard backward, selection.location >= item.prefixEnd else { return nil }
        } else {
            guard selection == item.line.contents || selection == item.line.range else { return nil }
        }

        let section = section(of: item, in: text)
        guard section.children.isEmpty, let next = sibling(of: item, on: section.next, in: text),
              next.number == number + 1 else { return nil }
        let changes = [(item.line.range, "")] + renumber(after: item, next: next, by: -1, in: text)
        return Self(replacements: changes, cursor: item.line.range.location)
    }

    static func forIndent(in text: NSString, at cursor: Int) -> Self? {
        guard let item = editableItem(in: text, at: cursor), let previous = previousPeer(of: item, in: text) else {
            return nil
        }
        let section = section(of: item, in: text)
        let previousSection = self.section(of: previous, in: text)
        var lastChild: Item?
        for line in previousSection.children {
            if let lastChild, line.indentWidth >= lastChild.contentIndent { continue }
            lastChild = editableItem(in: text, at: line.range.location)
        }
        let child = lastChild?.marker == item.marker ? lastChild : nil
        guard child?.number != maximumNumber else { return nil }
        let number = item.number.map { _ in (child?.number ?? 0) + 1 }
        let indent = child?.indent ?? String(repeating: " ", count: previous.contentIndent)
        let shifted = shift(item, children: section.children, to: indent, number: number)
        let next = sibling(of: item, on: section.next, in: text)
        let changes = shifted + renumber(after: item, next: next, by: -1, in: text)
        return Self(replacements: changes, cursor: cursorAfterShift(cursor, by: shifted[0]))
    }

    static func forOutdent(in text: NSString, at cursor: Int) -> Self? {
        guard let item = editableItem(in: text, at: cursor), let parent = parent(of: item, in: text) else { return nil }
        let numberAbove = parent.marker == item.marker ? parent.number : nil
        guard numberAbove != maximumNumber else { return nil }
        let number = item.number.map { _ in (numberAbove ?? 0) + 1 }
        let section = section(of: item, in: text)
        let parentSection = self.section(of: parent, in: text)
        let shifted = shift(item, children: section.children, to: parent.indent, number: number)
        let shiftedCursor = cursorAfterShift(cursor, by: shifted[0])
        let parentNext = sibling(of: parent, on: parentSection.next, in: text)
        let outerChanges = numberAbove == nil ? [] : renumber(after: parent, next: parentNext, by: 1, in: text)
        if section.end == parentSection.end {
            return Self(replacements: shifted + outerChanges, cursor: shiftedCursor)
        }

        // Move the item after the parent's remaining children so they stay with their parent.
        let removed = NSRange(location: item.line.range.location, length: section.end - item.line.range.location)
        let lastMovedLine = Line(in: text, at: section.end - 1)
        let destination = parentSection.end
        let needsNewline = Line(in: text, at: destination - 1).ending.length == 0
        let leadingNewline = needsNewline ? text.substring(with: lastMovedLine.ending) : ""
        let copied = NSRange(location: removed.location, length: removed.length - leadingNewline.utf16.count)
        let moved = Relocation(source: copied, destination: destination, changes: shifted, leadingNewline: leadingNewline)
        let next = sibling(of: item, on: section.next, in: text)
        let innerChanges = renumber(after: item, next: next, by: -1, in: text)
        let innerDelta = innerChanges.reduce(0) { $0 + $1.text.utf16.count - $1.range.length }
        let newStart = destination - removed.length + innerDelta + leadingNewline.utf16.count
        return Self(replacements: [(removed, "")] + innerChanges + outerChanges,
                    cursor: newStart + shiftedCursor - removed.location, relocation: moved)
    }

    private static func editableItem(in text: NSString, at location: Int) -> Item? {
        guard text.length > 0, (0...text.length).contains(location) else { return nil }
        let line = Line(in: text, at: location)
        guard let item = item(in: text, on: line), location <= NSMaxRange(line.contents),
              !MarkdownHighlighter.containsFencedCode(at: line.range.location, in: text) else { return nil }
        var ancestor = parent(of: item, in: text)
        if item.indentWidth >= 4, ancestor == nil { return nil }
        while let parent = ancestor {
            guard !MarkdownHighlighter.containsFencedCode(at: line.range.location, in: text,
                         from: NSMaxRange(parent.line.range), indentation: parent.contentIndent) else { return nil }
            ancestor = self.parent(of: parent, in: text)
        }
        return item
    }

    private static func item(in text: NSString, on line: Line) -> Item? {
        let content = text.substring(with: line.contents) as NSString
        let full = NSRange(location: 0, length: content.length)
        guard let match = marker.firstMatch(in: content as String, range: full) else { return nil }
        let digits = match.range(at: 2)
        let number = digits.location == NSNotFound ? nil : Int(content.substring(with: digits))
        let padding = match.range(at: 5)
        guard number != nil || padding.length > 0 else { return nil }
        let symbol = content.substring(with: match.range(at: number == nil ? 4 : 3))
        let taskRange = NSRange(location: NSMaxRange(match.range), length: content.length - NSMaxRange(match.range))
        let taskMatch = task.firstMatch(in: content as String, options: .anchored, range: taskRange)
        return Item(line: line, indent: content.substring(with: match.range(at: 1)), marker: symbol,
                    number: number, markerRange: NSRange(location: line.range.location, length: padding.location),
                    padding: content.substring(with: padding),
                    prefixEnd: line.range.location + (taskMatch.map { NSMaxRange($0.range) } ?? padding.location + padding.length),
                    isTask: taskMatch != nil)
    }

    private static func section(of item: Item, in text: NSString) -> Section {
        var end = NSMaxRange(item.line.range)
        var location = end
        var children: [Line] = []
        while location < text.length {
            let line = Line(in: text, at: location)
            location = NSMaxRange(line.range)
            if line.isBlank { continue }
            guard line.indentWidth >= item.contentIndent else { return Section(children: children, next: line, end: end) }
            children.append(line)
            end = location
        }
        return Section(children: children, next: nil, end: end)
    }

    private static func sibling(of item: Item, on line: Line?, in text: NSString) -> Item? {
        guard let line, line.indentWidth == item.indentWidth, let peer = self.item(in: text, on: line),
              peer.marker == item.marker else { return nil }
        return peer
    }

    private static func previousPeer(of item: Item, in text: NSString) -> Item? {
        var location = item.line.range.location
        while location > 0 {
            let line = Line(in: text, at: location - 1)
            location = line.range.location
            if line.isBlank || line.indentWidth > item.indentWidth { continue }
            return line.indentWidth == item.indentWidth ? self.item(in: text, on: line) : nil
        }
        return nil
    }

    private static func parent(of item: Item, in text: NSString) -> Item? {
        var location = item.line.range.location
        while location > 0 {
            let line = Line(in: text, at: location - 1)
            location = line.range.location
            if line.isBlank || line.indentWidth >= item.indentWidth { continue }
            if let parent = self.item(in: text, on: line) {
                return (parent.contentIndent..<parent.contentIndent + 4).contains(item.indentWidth) ? parent : nil
            }
            if line.indentWidth == 0 { return nil }
        }
        return nil
    }

    private static func renumber(after item: Item, next: Item?, by delta: Int, in text: NSString) -> [Change] {
        guard let number = item.number else { return [] }
        var changes: [Change] = []
        var expected = number + 1
        var next = next
        while let item = next, item.number == expected, (0...maximumNumber).contains(expected + delta) {
            let section = section(of: item, in: text)
            changes += shift(item, children: section.children, to: item.indent, number: expected + delta)
            next = sibling(of: item, on: section.next, in: text)
            expected += 1
        }
        return changes
    }

    private static func shift(_ item: Item, children: [Line], to indent: String, number: Int?) -> [Change] {
        let marker = (number.map(String.init) ?? "") + item.marker
        let newPrefix = indent + marker
        var changes: [Change] = [(item.markerRange, newPrefix)]
        let delta = item.contentIndent(with: indentWidth(indent), markerLength: marker.utf16.count) - item.contentIndent
        if delta != 0 {
            for line in children {
                let range = NSRange(location: line.range.location, length: line.indentLength)
                changes.append((range, String(repeating: " ", count: line.indentWidth + delta)))
            }
        }
        return changes
    }

    private static func cursorAfterShift(_ cursor: Int, by change: Change) -> Int {
        let offset = cursor - change.range.location
        let length = change.text.utf16.count
        return change.range.location + (offset < change.range.length ? min(offset, length) : offset + length - change.range.length)
    }

    private static func indentWidth(_ line: String, startingAt column: Int = 0) -> Int {
        var width = column
        for character in line {
            if character == " " { width += 1 }
            else if character == "\t" { width += 4 - width % 4 }
            else { break }
        }
        return width - column
    }
}

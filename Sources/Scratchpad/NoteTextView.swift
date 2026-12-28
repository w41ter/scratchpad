import AppKit
import ScratchpadCore
import UniformTypeIdentifiers

extension EditorLayout {
    func font(weight: NSFont.Weight = .regular) -> NSFont {
        let size = CGFloat(fontSize)
        if let fontFamily {
            let isBold = weight == .semibold
            let traits: NSFontTraitMask = isBold ? .boldFontMask : []
            let familyWeight = isBold ? 8 : (weight == .medium ? 6 : 5)
            if let font = NSFontManager.shared.font(withFamily: fontFamily, traits: traits, weight: familyWeight, size: size)
                ?? NSFontManager.shared.font(withFamily: fontFamily, traits: [], weight: 5, size: size) {
                return font
            }
        }
        return .systemFont(ofSize: size, weight: weight)
    }
}

final class NoteTextView: NSTextView, NSLayoutManagerDelegate {
    private let tabUndoManager = UndoManager()
    override var undoManager: UndoManager? { tabUndoManager }
    static let bodyFont = EditorLayout.defaultValue.font()
    private var editorLayout = EditorLayout.defaultValue
    var onPasteError: ((Error) -> Void)?
    private var highlighter = MarkdownHighlighter()
    private var highlightWork: DispatchWorkItem?
    private var codeBlockStarts: Set<Int> = []
    private var codeBlockLastLines: Set<NSRange> = []
    private static let codeBlockSpacing: CGFloat = 10
    var theme: EditorTheme = .solarizedLight {
        didSet { refreshThemeColors() }
    }
    private static func paragraphStyle(for layout: EditorLayout) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = CGFloat(layout.lineSpacing.rawValue)
        return paragraph
    }

    var bodyAttributes: [NSAttributedString.Key: Any] {
        [.font: editorLayout.font(), .foregroundColor: theme.text, .paragraphStyle: Self.paragraphStyle(for: editorLayout)]
    }

    func apply(layout: EditorLayout) {
        guard layout != editorLayout else { return }
        editorLayout = layout
        textContainerInset = NSSize(width: CGFloat(layout.horizontalInset.rawValue), height: textContainerInset.height)
        refreshThemeColors()
    }

    func refreshThemeColors() {
        highlighter = MarkdownHighlighter(theme: theme, editorLayout: editorLayout)
        if let storage = textStorage, storage.length > 0 {
            storage.addAttributes(bodyAttributes, range: NSRange(location: 0, length: storage.length))
        }
        typingAttributes = bodyAttributes
        refreshHighlighting()
        needsDisplay = true
    }

    override func didChangeText() {
        super.didChangeText()
        enqueueHighlighting()
    }

    private func enqueueHighlighting() {
        highlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshHighlighting() }
        highlightWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    override func unmarkText() {
        super.unmarkText()
        enqueueHighlighting()
    }

    func refreshHighlighting() {
        highlightWork?.cancel()
        highlightWork = nil
        guard !hasMarkedText() else { return }
        highlighter.apply(to: self)
        updateCodeBlockSpacing()
        typingAttributes = bodyAttributes
        needsDisplay = true
    }

    private func updateCodeBlockSpacing() {
        guard let layout = layoutManager else { return }
        let text = string as NSString
        let starts = Set(highlighter.fencedRanges.map(\.location))
        let lastLines = Set(highlighter.fencedRanges.map { block in
            text.lineRange(for: NSRange(location: max(0, NSMaxRange(block) - 1), length: 0))
        })
        let changed = starts.symmetricDifference(codeBlockStarts).map { NSRange(location: $0, length: 1) }
            + lastLines.symmetricDifference(codeBlockLastLines)
        codeBlockStarts = starts
        codeBlockLastLines = lastLines
        if layout.delegate !== self { layout.delegate = self }
        if let first = changed.map(\.location).min(), first < text.length,
           let last = changed.map(NSMaxRange).max() {
            let affected = NSRange(location: first, length: min(last, text.length) - first)
            layout.invalidateLayout(forCharacterRange: affected, actualCharacterRange: nil)
        }
    }

    func layoutManager(_ layoutManager: NSLayoutManager, paragraphSpacingBeforeGlyphAt glyphIndex: Int,
                       withProposedLineFragmentRect rect: NSRect) -> CGFloat {
        guard !codeBlockStarts.isEmpty else { return 0 }
        return codeBlockStarts.contains(layoutManager.characterIndexForGlyph(at: glyphIndex)) ? Self.codeBlockSpacing : 0
    }

    func layoutManager(_ layoutManager: NSLayoutManager, paragraphSpacingAfterGlyphAt glyphIndex: Int,
                       withProposedLineFragmentRect rect: NSRect) -> CGFloat {
        guard !codeBlockLastLines.isEmpty else { return 0 }
        let character = layoutManager.characterIndexForGlyph(at: glyphIndex)
        return codeBlockLastLines.contains { NSLocationInRange(character, $0) } ? Self.codeBlockSpacing : 0
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        theme.codeBackground.setFill()
        for block in codeBlockBackgroundRects() where block.intersects(rect) {
            NSBezierPath(roundedRect: block, xRadius: 6, yRadius: 6).fill()
        }
    }

    func codeBlockBackgroundRects() -> [NSRect] {
        guard let layout = layoutManager, let container = textContainer else { return [] }
        let origin = textContainerOrigin
        let inset = max(0, origin.x - 10)
        let width = bounds.width - inset * 2
        guard width > 0 else { return [] }
        let length = textStorage?.length ?? 0
        return highlighter.fencedRanges.compactMap { range in
            guard NSMaxRange(range) <= length else { return nil }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return nil }
            let block = layout.boundingRect(forGlyphRange: glyphs, in: container)
            return NSRect(x: bounds.minX + inset, y: block.minY + origin.y - 2, width: width, height: block.height + 4)
        }
    }

    override func insertNewline(_ sender: Any?) {
        if !applyListEdit({ MarkdownListEdit.forReturn(in: $0, at: $1.location) }) {
            super.insertNewline(sender)
        }
    }

    override func deleteBackward(_ sender: Any?) {
        if !applyListEdit(allowsSelection: true, { MarkdownListEdit.forDeletion(in: $0, selection: $1, backward: true) }) {
            super.deleteBackward(sender)
        }
    }

    override func deleteForward(_ sender: Any?) {
        if !applyListEdit(allowsSelection: true, { MarkdownListEdit.forDeletion(in: $0, selection: $1, backward: false) }) {
            super.deleteForward(sender)
        }
    }

    override func insertTab(_ sender: Any?) {
        if !applyListEdit({ MarkdownListEdit.forIndent(in: $0, at: $1.location) }) {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        if !applyListEdit({ MarkdownListEdit.forOutdent(in: $0, at: $1.location) }) {
            super.insertBacktab(sender)
        }
    }

    private func applyListEdit(allowsSelection: Bool = false, _ makeEdit: (NSString, NSRange) -> MarkdownListEdit?) -> Bool {
        let selection = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, allowsSelection || selection.length == 0,
              let storage = textStorage, let edit = makeEdit(string as NSString, selection) else { return false }

        var changes = edit.replacements.map { (range: $0.range, content: listText($0.text)) }
        if let move = edit.relocation {
            let copy = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: move.source))
            for (range, text) in move.changes.reversed() {
                let local = NSRange(location: range.location - move.source.location, length: range.length)
                copy.replaceCharacters(in: local, with: listText(text))
            }
            copy.insert(listText(move.leadingNewline), at: 0)
            changes.append((NSRange(location: move.destination, length: 0), copy))
            changes.sort { ($0.range.location, $0.range.length) < ($1.range.location, $1.range.length) }
        }

        let start = changes[0].range.location
        let end = NSMaxRange(changes[changes.count - 1].range)
        let range = NSRange(location: start, length: end - start)
        let replacement = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        for (part, content) in changes.reversed() {
            let local = NSRange(location: part.location - start, length: part.length)
            replacement.replaceCharacters(in: local, with: content)
        }
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return true }
        storage.replaceCharacters(in: range, with: replacement)
        setSelectedRange(NSRange(location: edit.cursor, length: 0))
        didChangeText()
        breakUndoCoalescing()
        scrollRangeToVisible(selectedRange())
        return true
    }

    private func listText(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: bodyAttributes)
    }

    private static let legacyRTFD = NSPasteboard.PasteboardType("NeXT RTFD pasteboard type")

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        let images = [UTType.jpeg, .heic, .gif, .bmp, .webP].map { NSPasteboard.PasteboardType($0.identifier) }
        var seen = Set<NSPasteboard.PasteboardType>()
        return ([.rtfd, Self.legacyRTFD, .png, .tiff, .fileURL, .string] + images + super.readablePasteboardTypes).filter {
            seen.insert($0).inserted
        }
    }

    override func paste(_ sender: Any?) {
        pasteContent(from: .general)
    }

    func pasteContent(from pasteboard: NSPasteboard) {
        guard isEditable else { return }
        do {
            // Preserve image attachments when copying a selection from this editor.
            if let data = pasteboard.data(forType: .rtfd) ?? pasteboard.data(forType: Self.legacyRTFD),
               let source = try? NSAttributedString(
                   data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd],
                   documentAttributes: nil
               ) {
                let content = NSMutableAttributedString(string: source.string, attributes: bodyAttributes)
                var hasImage = false
                source.enumerateAttribute(.attachment, in: NSRange(location: 0, length: source.length)) {
                    value, range, _ in
                    guard let attachment = value as? NSTextAttachment,
                          attachment.noteImage != nil else { return }
                    content.addAttribute(.attachment, value: attachment, range: range)
                    hasImage = true
                }
                if hasImage {
                    replaceSelection(with: content)
                    fitImagesToWidth()
                    return
                }
            }
            // Finder can include a TIFF file icon alongside the original image URL.
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                                  options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                for url in urls {
                    guard let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
                          type.conforms(to: .image),
                          let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { continue }
                    try insertImage(image, originalPNG: type.conforms(to: .png) ? data : nil)
                    return
                }
            }
            if let png = pasteboard.data(forType: .png), let image = NSImage(data: png) {
                try insertImage(image, originalPNG: png)
                return
            }
            if let tiff = pasteboard.data(forType: .tiff), let image = NSImage(data: tiff) {
                try insertImage(image)
                return
            }
            // Some apps expose JPEG/HEIC or other image UTIs instead of PNG/TIFF.
            for type in pasteboard.types ?? [] {
                if let contentType = UTType(type.rawValue), contentType.conforms(to: .image),
                   let data = pasteboard.data(forType: type), let image = NSImage(data: data) {
                    try insertImage(image)
                    return
                }
            }
            if let image = NSImage(pasteboard: pasteboard) {
                try insertImage(image)
                return
            }
            // Pasting formatted text always becomes literal text.
            if let text = pasteboard.string(forType: .string) {
                insertText(text, replacementRange: selectedRange())
            }
        } catch {
            onPasteError?(error)
        }
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
    override func pasteAsRichText(_ sender: Any?) { paste(sender) }

    private func insertImage(_ image: NSImage, originalPNG: Data? = nil) throws {
        let png: Data
        if let originalPNG {
            png = originalPNG
        } else {
            guard let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let encoded = bitmap.representation(using: .png, properties: [:]) else {
                throw ImageError.encodingFailed
            }
            png = encoded
        }
        let wrapper = FileWrapper(regularFileWithContents: png)
        wrapper.preferredFilename = "image-\(UUID().uuidString).png"
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        _ = fitImage(attachment, image: image, to: imageWidth)
        let content = NSMutableAttributedString(attachment: attachment)
        content.addAttributes(bodyAttributes, range: NSRange(location: 0, length: content.length))
        replaceSelection(with: content)
    }

    private func replaceSelection(with content: NSAttributedString) {
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: content.string) else { return }
        textStorage?.replaceCharacters(in: range, with: content)
        setSelectedRange(NSRange(location: range.location + content.length, length: 0))
        didChangeText()
        typingAttributes = bodyAttributes
        refreshHighlighting()
        scrollRangeToVisible(selectedRange())
    }

    func normalizeTextStyle() {
        guard let textStorage else { return }
        textStorage.addAttributes(bodyAttributes, range: NSRange(location: 0, length: textStorage.length))
        typingAttributes = bodyAttributes
        refreshHighlighting()
    }

    func contentForSaving() -> NSAttributedString? {
        guard let textStorage else { return nil }
        let content = NSMutableAttributedString(attributedString: textStorage)
        content.addAttributes([.font: Self.bodyFont, .paragraphStyle: Self.paragraphStyle(for: .defaultValue)],
                              range: NSRange(location: 0, length: content.length))
        return content
    }

    private var imageWidth: CGFloat {
        max(1, (textContainer?.containerSize.width ?? 480) - 10)
    }

    func fitImagesToWidth() {
        guard let textStorage else { return }
        let width = imageWidth
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) {
            value, range, _ in
            guard let attachment = value as? NSTextAttachment,
                  let image = attachment.noteImage,
                  fitImage(attachment, image: image, to: width) else { return }
            layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
            layoutManager?.invalidateDisplay(forCharacterRange: range)
        }
    }

    private func fitImage(_ attachment: NSTextAttachment, image: NSImage, to width: CGFloat) -> Bool {
        let scale = min(1, width / max(1, image.size.width))
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let bounds = NSRect(origin: .zero, size: size)
        if attachment.bounds == bounds, attachment.attachmentCell is NoteImageCell { return false }
        attachment.bounds = bounds
        let displayImage = image.copy() as? NSImage ?? image
        displayImage.size = size
        // TextKit 1 draws the cell. Setting NSTextAttachment.image would discard the saved file wrapper.
        attachment.attachmentCell = NoteImageCell(imageCell: displayImage)
        return true
    }

    private enum ImageError: LocalizedError {
        case encodingFailed
        var errorDescription: String? { "图片无法转换为 PNG，请重新复制后粘贴。" }
    }
}

private final class NoteImageCell: NSTextAttachmentCell {}

extension NSTextAttachment {
    var noteImage: NSImage? {
        if let data = fileWrapper?.regularFileContents ?? contents, let decoded = NSImage(data: data) {
            return decoded
        }
        return image ?? (attachmentCell as? NSTextAttachmentCell)?.image
    }
}

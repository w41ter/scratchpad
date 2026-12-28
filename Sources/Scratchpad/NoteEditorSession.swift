import AppKit
import ScratchpadCore

/// Keep a separate text system so selection, scrolling and undo belong to each tab.
final class NoteEditorSession {
    let editor = NoteTextView(frame: .zero)
    let scroll = OverlayScrollView(orientation: .vertical)
    var savedScrollOrigin: NSPoint?

    init(content: NSAttributedString, theme: EditorTheme = .solarizedLight, layout: EditorLayout = .defaultValue,
         delegate: NSTextViewDelegate?, onPasteError: @escaping (Error) -> Void) {
        scroll.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        scroll.indicatorColor = theme.secondary
        scroll.borderType = .noBorder
        scroll.drawsBackground = true
        scroll.backgroundColor = theme.background

        editor.theme = theme
        editor.delegate = delegate
        editor.isRichText = true
        editor.importsGraphics = true
        editor.allowsImageEditing = false
        editor.allowsUndo = true
        editor.usesFontPanel = false
        editor.smartInsertDeleteEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainerInset = NSSize(width: CGFloat(EditorLayout.defaultValue.horizontalInset.rawValue), height: 18)
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 580, height: CGFloat.greatestFiniteMagnitude)
        editor.font = NoteTextView.bodyFont
        editor.backgroundColor = theme.background
        editor.textColor = theme.text
        editor.insertionPointColor = theme.text
        editor.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.text]
        editor.typingAttributes = editor.bodyAttributes
        editor.onPasteError = onPasteError
        scroll.documentView = editor
        editor.apply(layout: layout)
        editor.textStorage?.setAttributedString(content)
        editor.normalizeTextStyle()
        editor.fitImagesToWidth()
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    }

    func apply(layout: EditorLayout) {
        editor.apply(layout: layout)
        editor.fitImagesToWidth()
    }

    func apply(theme: EditorTheme) {
        scroll.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        scroll.indicatorColor = theme.secondary
        scroll.backgroundColor = theme.background
        editor.backgroundColor = theme.background
        editor.textColor = theme.text
        editor.insertionPointColor = theme.text
        editor.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.text]
        editor.theme = theme
    }
}

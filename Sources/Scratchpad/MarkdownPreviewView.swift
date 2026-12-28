import AppKit
import ScratchpadCore
import WebKit

final class MarkdownPreviewView: NSView, WKNavigationDelegate {
    private struct Document {
        let markdown: String
        let images: [String]

        init(_ content: NSAttributedString) {
            let text = NSMutableString(string: content.string)
            var images: [String] = []
            content.enumerateAttribute(.attachment, in: NSRange(location: 0, length: content.length), options: .reverse) {
                value, range, _ in
                guard let attachment = value as? NSTextAttachment else { return }
                let png: Data?
                if let data = attachment.fileWrapper?.regularFileContents ?? attachment.contents,
                   data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) {
                    png = data
                } else {
                    png = attachment.noteImage?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?
                        .representation(using: .png, properties: [:])
                }
                guard let png else { return }
                text.replaceCharacters(in: range, with: "![便签图片](scratchpad-attachment:\(images.count))")
                images.append("data:image/png;base64," + png.base64EncodedString())
            }
            markdown = text as String
            self.images = images
        }
    }

    private static let assets: Result<(page: String, scripts: [String]), Error> = Result {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        func read(_ name: String, type: String, directory: String = "MarkdownPreview") throws -> String {
            guard let url = bundle.url(forResource: name, withExtension: type, subdirectory: directory) else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try String(contentsOf: url, encoding: .utf8)
        }
        return (try read("preview", type: "html"), [
            try read("markdown-it.min", type: "js"),
            try read("highlight.min", type: "js"),
            try read("highlight-dart.min", type: "js"),
            try read("mermaid.min", type: "js", directory: "Mermaid"),
            try read("preview", type: "js")
        ])
    }

    let webView: WKWebView
    private let status = NSTextField(labelWithString: "正在载入预览…")
    private var theme: EditorTheme
    private var document: Document?
    private var work: DispatchWorkItem?
    private var ready = false
    private(set) var isRendered = false
    private var revision = 0
    private var hasRetriedLoad = false

    init(theme: EditorTheme) {
        self.theme = theme
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if case let .success(assets) = Self.assets {
            for script in assets.scripts {
                config.userContentController.addUserScript(WKUserScript(
                    source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
            }
        }
        webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = theme.background.cgColor
        webView.setAccessibilityLabel("Markdown 预览")
        webView.navigationDelegate = self
        status.textColor = theme.secondary
        status.font = .systemFont(ofSize: 13)
        for view in [webView, status] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
            status.centerXAnchor.constraint(equalTo: centerXAnchor),
            status.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        loadPage()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { work?.cancel() }

    func update(_ content: NSAttributedString, theme: EditorTheme, resetScroll: Bool = false) {
        self.theme = theme
        layer?.backgroundColor = theme.background.cgColor
        status.textColor = theme.secondary
        work?.cancel()
        isRendered = false
        revision += 1
        let current = revision
        let work = DispatchWorkItem { [weak self] in
            guard let self, current == revision else { return }
            document = Document(content)
            render(resetScroll: resetScroll)
            self.work = nil
        }
        self.work = work
        if resetScroll { work.perform() }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work) }
    }

    private func loadPage() {
        switch Self.assets {
        case .success(let assets): webView.loadHTMLString(assets.page, baseURL: nil)
        case .failure:
            status.stringValue = "无法加载 Markdown 预览资源。"
            status.isHidden = false
        }
    }

    private func render(resetScroll: Bool = false) {
        guard ready, let document else { return }
        var palette = [
            "paper": theme.background, "ink": theme.text, "secondary": theme.secondary, "border": theme.codeBackground,
            "code": theme.codeBackground, "accent": theme.blue, "cyan": theme.cyan, "violet": theme.violet,
            "green": theme.green, "orange": theme.orange, "muted": theme.muted,
            "link": theme.markdownColor(.link), "quote": theme.markdownColor(.quote),
            "inline-code": theme.markdownColor(.inlineCode)
        ].mapValues(\.htmlHex)
        for role in [MarkdownColorRole.heading, .bold, .italic] {
            palette[role.rawValue] = theme.customColors[role] == nil ? "inherit" : theme.markdownColor(role).htmlHex
        }
        let current = revision
        webView.callAsyncJavaScript(
            """
            if (reset) window.scrollTo(0, 0);
            window.renderScratchpad(source, images, palette, dark, reset);
            """,
            arguments: ["source": document.markdown, "images": document.images, "palette": palette,
                        "dark": theme.isDark, "reset": resetScroll],
            in: nil, in: .page
        ) { [weak self] result in
            guard let self, current == revision else { return }
            if case .success = result {
                status.isHidden = true
                isRendered = true
                hasRetriedLoad = false
            } else {
                status.stringValue = "无法渲染 Markdown 预览。"
                status.isHidden = false
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        render()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        isRendered = false
        status.isHidden = false
        if hasRetriedLoad {
            status.stringValue = "预览已停止。重新打开文档预览可重试。"
        } else {
            hasRetriedLoad = true
            status.stringValue = "正在重新载入预览…"
            loadPage()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        ready = false
        status.stringValue = "无法加载 Markdown 预览。"
        status.isHidden = false
    }
}

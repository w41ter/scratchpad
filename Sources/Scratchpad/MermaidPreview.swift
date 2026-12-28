import AppKit
import ScratchpadCore
import WebKit

final class MermaidPreview: NSObject, NSWindowDelegate, WKNavigationDelegate {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 580, height: 440),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
    )
    let webView: WKWebView
    private let status = NSTextField(wrappingLabelWithString: "正在渲染…")
    private weak var storage: NSTextStorage?
    private var openingMarker: NSRange?
    private var source: String?
    private var renderWork: DispatchWorkItem?
    private var revision = 0
    private var pageReady = false
    private var pageFailed = false
    private var placed = false
    private var theme: EditorTheme
    private var themeMode: ThemeMode

    private static let runtime: Result<String, Error> = Result {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        let url = bundle.url(forResource: "mermaid.min", withExtension: "js", subdirectory: "Mermaid")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        return try String(contentsOf: url, encoding: .utf8)
    }

    init(source: String? = nil, theme: EditorTheme = .solarizedLight, themeMode: ThemeMode = .light) {
        self.source = source
        self.theme = theme
        self.themeMode = themeMode
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        if case let .success(script) = Self.runtime {
            configuration.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
            configuration.userContentController.addUserScript(
                WKUserScript(source: Self.canvasControls, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            )
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        window.title = "Mermaid 预览"
        window.minSize = NSSize(width: 360, height: 240)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.appearance = themeMode.windowAppearance
        window.backgroundColor = theme.background
        window.delegate = self
        webView.navigationDelegate = self

        status.isSelectable = true
        status.maximumNumberOfLines = 5
        status.font = .systemFont(ofSize: 12)
        status.textColor = theme.text
        status.backgroundColor = theme.background.withAlphaComponent(0.96)
        status.drawsBackground = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        status.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        window.contentView = content
        content.addSubview(webView)
        content.addSubview(status)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: content.topAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            status.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -10)
        ])

        switch Self.runtime {
        case .success:
            webView.loadHTMLString(Self.page(background: theme.backgroundHex), baseURL: nil)
        case .failure:
            showStatus("无法加载应用内的 Mermaid 脚本。")
        }
    }

    func applyTheme(_ newTheme: EditorTheme, mode: ThemeMode) {
        theme = newTheme
        themeMode = mode
        window.appearance = mode.windowAppearance
        window.backgroundColor = newTheme.background
        status.textColor = newTheme.text
        status.backgroundColor = newTheme.background.withAlphaComponent(0.96)
        if pageFailed {
            pageFailed = false
            pageReady = false
            webView.loadHTMLString(Self.page(background: newTheme.backgroundHex), baseURL: nil)
            return
        }
        guard pageReady else { return }
        webView.evaluateJavaScript("document.body.style.background = '\(newTheme.backgroundHex)';")
        revision += 1
        renderWork?.cancel()
        if let source { render(source, revision: revision) }
    }

    func show(beside editorWindow: NSWindow) {
        if !placed, let screen = editorWindow.screen {
            let available = screen.visibleFrame
            let editor = editorWindow.frame
            let gap: CGFloat = 12
            let right = available.maxX - editor.maxX
            let left = editor.minX - available.minX
            let width = min(window.frame.width, max(window.minSize.width, max(left, right) - gap))
            let height = min(window.frame.height, available.height)
            let idealX = right >= width + gap || right >= left ? editor.maxX + gap : editor.minX - gap - width
            let x = max(available.minX, min(idealX, available.maxX - width))
            let y = max(available.minY, min(editor.maxY, available.maxY) - height)
            window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: false)
            placed = true
        }
        window.orderFront(nil)
    }

    func follow(_ block: MarkdownHighlighter.FencedBlock, in storage: NSTextStorage) {
        guard case .success = Self.runtime else { return }
        if self.storage !== storage || openingMarker != block.openingMarkerRange {
            stopObserving()
            self.storage = storage
            openingMarker = block.openingMarkerRange
            NotificationCenter.default.addObserver(self, selector: #selector(storageDidChange(_:)),
                name: NSTextStorage.didProcessEditingNotification, object: storage)
            source = nil
            showStatus("正在渲染…")
            clearDiagram()
        }
        if pageFailed {
            pageFailed = false
            webView.loadHTMLString(Self.page(background: theme.backgroundHex), baseURL: nil)
        }
        let text = storage.string as NSString
        updateSource(text.substring(with: block.contentRange), immediately: true)
    }

    func isFollowing(_ storage: NSTextStorage) -> Bool {
        self.storage === storage
    }

    func windowWillClose(_ notification: Notification) {
        stopObserving()
        openingMarker = nil
        source = nil
        revision += 1
        renderWork?.cancel()
    }

    private func stopObserving() {
        NotificationCenter.default.removeObserver(self, name: NSTextStorage.didProcessEditingNotification, object: nil)
        storage = nil
    }

    @objc private func storageDidChange(_ notification: Notification) {
        guard let storage, storage.editedMask.contains(.editedCharacters), var marker = openingMarker else { return }
        let edit = storage.editedRange
        let delta = storage.changeInLength
        let oldEnd = NSMaxRange(edit) - delta
        if oldEnd <= marker.location {
            marker.location += delta
        } else if edit.location <= marker.location {
            // If the original opening marker was removed, the next block may occupy its old position.
            guard oldEnd < NSMaxRange(marker) else {
                openingMarker = nil
                updateSource(nil)
                return
            }
            marker.location = edit.location
        }
        openingMarker = marker

        let text = storage.string as NSString
        guard marker.location < text.length,
              let block = MarkdownHighlighter.mermaidBlock(in: text, at: marker.location),
              NSLocationInRange(marker.location, block.openingMarkerRange) else {
            updateSource(nil)
            return
        }
        openingMarker = block.openingMarkerRange
        updateSource(text.substring(with: block.contentRange))
    }

    private func updateSource(_ value: String?, immediately: Bool = false) {
        guard value != source else { return }
        source = value
        revision += 1
        renderWork?.cancel()
        guard let value else {
            showStatus("找不到原来的 Mermaid 代码块。可从编辑器重新打开预览。")
            return
        }
        guard pageReady else { return }
        if immediately {
            render(value, revision: revision)
        } else {
            let current = revision
            let work = DispatchWorkItem { [weak self] in
                self?.render(value, revision: current)
            }
            renderWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageReady = true
        webView.evaluateJavaScript("document.body.style.background = '\(theme.backgroundHex)';")
        if let source { render(source, revision: revision) }
    }

    private func render(_ source: String, revision current: Int) {
        guard current == revision else { return }
        webView.callAsyncJavaScript(Self.render,
            arguments: ["source": source, "id": "scratchpad-diagram-\(current)",
                        "diagramTheme": theme.isDark ? "dark" : "default"], in: nil, in: .page) { [weak self] result in
            guard let self, current == revision else { return }
            switch result {
            case let .success(output as [String: String]):
                if let svg = output["svg"] {
                    webView.callAsyncJavaScript(Self.showSVG, arguments: ["svg": svg], in: nil, in: .page) { [weak self] result in
                        guard let self, current == revision else { return }
                        switch result {
                        case .success: status.isHidden = true
                        case let .failure(error): showStatus(error.localizedDescription)
                        }
                    }
                } else {
                    let error = output["error"] ?? "未知错误"
                    showStatus("Mermaid 无法渲染\n\(error)")
                }
            case .success:
                showStatus("无法读取 Mermaid 渲染结果。")
            case let .failure(error):
                showStatus("Mermaid 无法渲染\n\(error.localizedDescription)")
            }
        }
    }

    private func clearDiagram() {
        guard pageReady else { return }
        webView.evaluateJavaScript("""
        document.querySelector("#diagram").replaceChildren();
        document.querySelector("#viewport").dispatchEvent(new Event("resetview"));
        """)
    }

    private func showStatus(_ message: String) {
        status.stringValue = message
        status.isHidden = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        pageReady = false
        pageFailed = true
        showStatus("无法加载预览\n\(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageReady = false
        pageFailed = true
        revision += 1
        renderWork?.cancel()
        showStatus("预览已停止。可从编辑器重新打开。")
    }

    private static func page(background: String) -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy"
              content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; base-uri 'none'; form-action 'none'">
        <style>
          html, body, #viewport, #diagram { width: 100%; height: 100%; margin: 0; overflow: hidden; }
          body { background: \(background); }
          #viewport { user-select: none; touch-action: none; }
          #viewport:has(svg) { cursor: grab; }
          #viewport.dragging { cursor: grabbing; }
          #diagram { transform-origin: 0 0; }
          #diagram > svg { display: block; width: 100%; height: 100%; max-width: none !important; }
        </style>
        <main id="viewport" aria-label="Mermaid 图"><div id="diagram"></div></main>
        """
    }

    private static let canvasControls = """
    (() => {
      const viewport = document.querySelector("#viewport");
      const diagram = document.querySelector("#diagram");
      let scale = 1;
      let x = 0;
      let y = 0;
      let drag;

      function positionDiagram() {
        diagram.style.transform = `translate(${x}px, ${y}px) scale(${scale})`;
      }

      viewport.addEventListener("wheel", event => {
        if (!diagram.firstElementChild || event.deltaY === 0) return;
        event.preventDefault();
        const units = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? viewport.clientHeight : 1;
        const next = Math.min(8, Math.max(0.25, scale * Math.exp(-event.deltaY * units * 0.003)));
        const ratio = next / scale;
        const bounds = viewport.getBoundingClientRect();
        const pointerX = event.clientX - bounds.left;
        const pointerY = event.clientY - bounds.top;
        x = pointerX - (pointerX - x) * ratio;
        y = pointerY - (pointerY - y) * ratio;
        scale = next;
        positionDiagram();
      }, { passive: false });

      viewport.addEventListener("pointerdown", event => {
        if (event.button !== 0 || drag || !diagram.firstElementChild) return;
        event.preventDefault();
        if (event.isTrusted) viewport.setPointerCapture(event.pointerId);
        drag = { id: event.pointerId, x: event.clientX, y: event.clientY };
        viewport.classList.add("dragging");
      });

      viewport.addEventListener("pointermove", event => {
        if (drag?.id !== event.pointerId) return;
        x += event.clientX - drag.x;
        y += event.clientY - drag.y;
        drag.x = event.clientX;
        drag.y = event.clientY;
        positionDiagram();
      });

      function stopDragging(event) {
        if (drag?.id !== event.pointerId) return;
        drag = undefined;
        viewport.classList.remove("dragging");
      }
      viewport.addEventListener("pointerup", stopDragging);
      viewport.addEventListener("pointercancel", stopDragging);
      viewport.addEventListener("lostpointercapture", stopDragging);

      function resetView() {
        scale = 1;
        x = 0;
        y = 0;
        if (drag && viewport.hasPointerCapture(drag.id)) viewport.releasePointerCapture(drag.id);
        drag = undefined;
        viewport.classList.remove("dragging");
        diagram.style.transform = "";
      }
      viewport.addEventListener("resetview", resetView);
      viewport.addEventListener("dblclick", resetView);
    })();
    """

    private static let render = """
    if (!source.trim()) return { error: "代码块为空" };
    try {
      mermaid.initialize({ startOnLoad: false, securityLevel: "strict", suppressErrorRendering: true, theme: diagramTheme });
      const { svg } = await mermaid.render(id, source);
      return { svg };
    } catch (error) {
      return { error: String(error?.message ?? error?.str ?? error) };
    }
    """

    private static let showSVG = """
    const diagram = document.querySelector("#diagram");
    diagram.innerHTML = svg;
    diagram.querySelector("svg")?.setAttribute("preserveAspectRatio", "xMidYMid meet");
    return true;
    """
}

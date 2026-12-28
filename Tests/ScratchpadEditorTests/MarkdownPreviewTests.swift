import AppKit
import ScratchpadCore
import WebKit
import XCTest
@testable import Scratchpad

final class MarkdownPreviewTests: XCTestCase {
    func testCustomColorsApplyAndResetInRenderedMarkdown() throws {
        _ = NSApplication.shared
        let base = EditorTheme.solarizedLight
        let custom = CustomMarkdownTheme(name: "测试主题", base: .solarizedLight, colors: [
            .heading: 0x112233, .link: 0x223344, .bold: 0x334455, .italic: 0x445566,
            .quote: 0x556677, .inlineCode: 0x667788, .codeBackground: 0xe0d8c0
        ])
        let preview = MarkdownPreviewView(theme: base)
        let source = NSAttributedString(string: """
        # Heading

        **Bold** _Italic_ [Link](https://example.com) `Inline`

        > Quote

        ```swift
        let count = 42
        ```
        """)

        func render(_ palette: EditorTheme) {
            preview.update(source, theme: palette, resetScroll: true)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in preview.isRendered }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        }

        func assertColors(_ expected: [String]) {
            let checked = expectation(description: "Markdown colors")
            preview.webView.callAsyncJavaScript("""
                const colors = ['h1', 'a', 'strong', 'em', 'blockquote', 'p code', '.hljs-keyword']
                    .map(selector => getComputedStyle(document.querySelector(selector)).color);
                return [...colors, getComputedStyle(document.querySelector('pre')).backgroundColor];
                """, arguments: [:], in: nil, in: .page) { result in
                XCTAssertEqual(try? result.get() as? [String], expected)
                checked.fulfill()
            }
            wait(for: [checked], timeout: 4)
        }

        render(MarkdownTheme.resolve(custom))
        assertColors(["rgb(17, 34, 51)", "rgb(34, 51, 68)", "rgb(51, 68, 85)", "rgb(68, 85, 102)",
                      "rgb(85, 102, 119)", "rgb(102, 119, 136)", "rgb(0, 91, 169)", "rgb(224, 216, 192)"])
        render(base)
        assertColors(["rgb(52, 73, 81)", "rgb(0, 91, 169)", "rgb(52, 73, 81)", "rgb(52, 73, 81)",
                      "rgb(81, 99, 107)", "rgb(0, 107, 97)", "rgb(0, 91, 169)", "rgb(234, 224, 199)"])
    }

    func testRendersTablesCodeTasksAndMermaidOffline() throws {
        _ = NSApplication.shared
        let preview = MarkdownPreviewView(theme: .solarizedLight)
        let text = NSMutableAttributedString(string: """
        # 项目

        | Name | State |
        | --- | --- |
        | A | Ready |

        - [x] 完成

        ```kotlin
        val ready = true
        ```

        ```mermaid
        flowchart LR
        A[开始] --> B[结束]
        ```

        <script>window.invalid = true</script>
        """)
        let image = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { rect in
            NSColor.black.setFill()
            rect.fill()
            return true
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let attachment = NSTextAttachment(fileWrapper: FileWrapper(regularFileWithContents: png))
        text.append(NSAttributedString(string: "\n\n"))
        text.append(NSAttributedString(attachment: attachment))
        preview.update(text, theme: .solarizedLight, resetScroll: true)

        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in preview.isRendered }, object: nil)
        guard XCTWaiter.wait(for: [ready], timeout: 8) == .completed else {
            XCTFail("Markdown preview failed to load")
            return
        }

        let rendered = expectation(description: "Offline Markdown is rendered")
        preview.webView.callAsyncJavaScript("""
            return await new Promise(resolve => {
                const check = () => {
                    if (!document.querySelector("figure.diagram svg")) return;
                    observer.disconnect();
                    resolve([
                        document.querySelector("h1")?.textContent === "项目",
                        document.querySelector("table tbody td")?.textContent === "A",
                        document.querySelector(".hljs-keyword")?.textContent === "val",
                        document.querySelector(".checkbox")?.textContent === "☑",
                        document.querySelector("figure.diagram svg")?.textContent.includes("结束"),
                        document.querySelector("article").textContent.includes("<script>"),
                        window.invalid === undefined,
                        document.querySelector("img")?.getAttribute("src")?.startsWith("data:image/png;base64,"),
                        getComputedStyle(document.documentElement, "::-webkit-scrollbar").width === "4px",
                        getComputedStyle(document.querySelector("pre"), "::-webkit-scrollbar").height === "4px"
                    ]);
                };
                const observer = new MutationObserver(check);
                observer.observe(document, { childList: true, subtree: true });
                check();
            });
            """, arguments: [:], in: nil, in: .page) { result in
            XCTAssertEqual(try? result.get() as? [Bool], Array(repeating: true, count: 10))
            rendered.fulfill()
        }
        wait(for: [rendered], timeout: 12)
    }
}

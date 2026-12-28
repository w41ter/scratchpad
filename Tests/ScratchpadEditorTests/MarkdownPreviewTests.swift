import AppKit
import WebKit
import XCTest
@testable import Scratchpad

final class MarkdownPreviewTests: XCTestCase {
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

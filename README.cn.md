# Scratchpad · macOS 菜单栏便签

[English](README.md)

Scratchpad 是一款 macOS 菜单栏便签工具。用全局快捷键就能唤出默认置顶的窗口，随时写 Markdown 笔记、粘贴截图。

## 主要功能

- 用标签页管理多份笔记，支持 Markdown 和代码语法高亮、自动续写列表和内嵌图片。
- 编辑器显示带高亮的 Markdown 源码。点击工具栏的 **文档预览** 可在浮窗查看完整排版、表格、代码高亮、粘贴图片和 Mermaid 图。
- 窗口、标签和工具栏采用独立的浅色或深色外观，编辑区使用单独的纸面配色。编辑器主题按浅色和深色分组，提供经典浅色、宣纸、墨夜和沧海四套配色。
- 在独立窗口离线预览 Mermaid 图表，编辑时自动刷新。
- 自动保存笔记到 `~/Library/Application Support/Scratchpad/tabs.plist`，启动时恢复标签页和窗口位置。

## 使用方式

1. 按 `Shift + Command + D` 显示或聚焦笔记窗口。窗口已有焦点时，按此快捷键会保存并隐藏窗口。
2. 点击 `+` 或按 `Command + T` 新建标签页，点击当前标签页的名称即可重命名（输入框会随输入内容自动变宽），拖动标签页可调整顺序。
3. 按 `Command + V` 粘贴图片或截图，按 `Command + S` 手动保存。
4. 将光标放在用三反引号包围的 `mermaid` 代码块内，按 `Option + Command + M` 预览图表。

点击窗口右上角的齿轮或菜单栏的 **设置…**。在 **通用** 中录入全局快捷键，点击 **保存快捷键** 后生效。**始终置顶** 默认开启，切换后立即生效并自动保存。在 **应用外观** 中选择浅色、深色或跟随系统。在 **编辑器** 中从浅色、深色主题卡片中选择配色，改动即时生效并自动记住。编辑区默认跟随应用外观，浅色用宣纸，深色用墨夜。要使用 Solarized 风格的暖色纸面，请选择 **经典浅色 · Solarized Light**。

## 构建与运行

需要 macOS 13 或更高版本、Swift 5.9 或更高版本，以及 Xcode 或 Xcode Command Line Tools 提供的 macOS SDK。

```sh
bash scripts/build-app.sh
open dist/Scratchpad.app
```

脚本生成供本机使用的 ad-hoc 签名应用包，并内置 markdown-it、highlight.js 和 Mermaid，支持离线预览。日常开发可用 `swift build` 编译，使用 `swift test` 运行测试。

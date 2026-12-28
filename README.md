# Scratchpad · macOS Menu Bar Notepad

[简体中文](README.cn.md)

Scratchpad is a macOS menu bar notepad for quick notes. A global keyboard shortcut brings up a window that stays on top by default for writing Markdown and pasting screenshots while you work in other apps.

## Features

- Organize notes in tabs with Markdown and code syntax highlighting, automatic list continuation, and inline images.
- Edit highlighted Markdown source. **文档预览** (Document Preview) opens a floating preview and shows the formatted document with tables, highlighted code, pasted images, and Mermaid diagrams.
- Choose the window appearance and editor palette independently. Editor palettes are grouped into light and dark options, with four palette cards in Settings.
- Preview Mermaid diagrams in a separate window that updates as you edit and works offline.
- Save notes automatically to `~/Library/Application Support/Scratchpad/tabs.plist` and restore your tabs and window position on launch.

## Usage

1. Press `Shift + Command + D` to show or focus the notes window. Press it while the window is focused to save and hide it.
2. Click `+` or press `Command + T` to add a tab, click the active tab’s name to rename it (the rename field widens as you type), or drag tabs to reorder them.
3. Press `Command + V` to paste an image or screenshot, and `Command + S` to save manually.
4. Place the cursor inside a fenced `mermaid` code block and press `Option + Command + M` to preview the diagram.

Open **设置…** (Settings) from the top-right gear or the Scratchpad menu bar icon. Use **通用** (General) to record and save a global shortcut or toggle **始终置顶** (Always on Top). The toggle is on by default, applies immediately, and is saved automatically. In **应用外观** (App Appearance), select light, dark, or follow system. In **编辑器** (Editor), choose a palette. The change applies immediately and is saved automatically. The default editor palette follows the app appearance, using Xuan Paper in light mode and Ink Night in dark mode. Select **经典浅色 · Solarized Light** for the warm Solarized paper palette.

## Build and run

Requires macOS 13 or later and Swift 5.9 or later with the macOS SDK from Xcode or Xcode Command Line Tools.

```sh
bash scripts/build-app.sh
open dist/Scratchpad.app
```

The script builds an ad-hoc signed app bundle for local use and includes markdown-it, highlight.js, and Mermaid for offline preview. Use `swift build` for a development build and `swift test` to run the tests.

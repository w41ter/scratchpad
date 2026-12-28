#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
app_dir="$project_dir/dist/Scratchpad.app"
mkdir -p "$app_dir/Contents/MacOS"
mermaid_dir="$app_dir/Contents/Resources/Mermaid"
preview_dir="$app_dir/Contents/Resources/MarkdownPreview"
mkdir -p "$mermaid_dir" "$preview_dir"
cp "$project_dir"/Sources/Scratchpad/MarkdownPreview/* "$preview_dir/"
cp "$project_dir/Sources/Scratchpad/Mermaid/mermaid.min.js" "$project_dir/Sources/Scratchpad/Mermaid/LICENSE" "$mermaid_dir/"
# Rename the new binary into place so a running app keeps its executable intact.
binary_tmp="$(mktemp "$app_dir/Contents/MacOS/.Scratchpad.XXXXXX")"
cp "$bin_dir/Scratchpad" "$binary_tmp"
chmod 755 "$binary_tmp"
mv -f "$binary_tmp" "$app_dir/Contents/MacOS/Scratchpad"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
codesign --force --sign - "$app_dir"
printf '已生成：%s\n' "$app_dir"

#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "== Syntax parse"
git ls-files -z -- '*.swift' ':(exclude)research/' ':(exclude)scripts/' | xargs -0 swiftc -frontend -parse
echo "Syntax parse passed."

echo "== Screenshot save"
swiftc -module-cache-path "$work/mc" Upshot/ScreenshotEditFileTransaction.swift scripts/check-screenshot-save.swift -o "$work/save-check"
"$work/save-check"

echo "== Editor viewport"
mkdir -p "$work/viewport"
for f in Upshot/AnnotationCanvasViewport.swift scripts/check-editor-viewport.swift; do
    sed 's/^import CoreGraphics/import Foundation/' "$f" > "$work/viewport/$(basename "$f")"
done
swiftc -module-cache-path "$work/mc" "$work/viewport/"*.swift -o "$work/viewport-check"
"$work/viewport-check"

echo "== Generated render-state sources"
node scripts/update-render-state-sources.mjs
git diff --exit-code --stat Upshot/StateRenderSource.swift
echo "Upshot/StateRenderSource.swift is current."

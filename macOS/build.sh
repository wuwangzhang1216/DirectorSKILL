#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build"
mkdir -p "$out"
tmp="$(mktemp -d "$out/director.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Director.app"
contents="$app/Contents"
skill="$contents/Resources/DirectorSKILL"
mkdir -p "$contents/MacOS" "$skill/scripts" "$tmp/Director.iconset"
cp macOS/Info.plist "$contents/"
cp SKILL.md LICENSE requirements.txt "$skill/"
cp scripts/*.py scripts/LICENSE.animate-shots "$skill/scripts/"
cp -R references assets "$skill/"
python="$(command -v python3)"
if [[ -x .venv/bin/python3 ]]; then python="$PWD/.venv/bin/python3"; fi
printf '%s\n' "$python" > "$skill/interpreter"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  macOS/*.swift -o "$contents/MacOS/Director"
xcrun swiftc -swift-version 5 macOS/Slate.swift macOS/tools/Icon.swift -o "$tmp/icon"
"$tmp/icon" "$tmp/Director.iconset"
iconutil -c icns "$tmp/Director.iconset" -o "$contents/Resources/Director.icns"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$out/Director.app" ]]; then mv "$out/Director.app" "$tmp/old.app"; fi
mv "$app" "$out/"
printf 'Built %s\n' "$out/Director.app"

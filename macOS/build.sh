#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build"
mkdir -p "$out"
tmp="$(mktemp -d "$out/danru.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Danru.app"
contents="$app/Contents"
skill="$contents/Resources/DirectorSKILL"
mkdir -p "$contents/MacOS" "$skill/scripts" "$tmp/Danru.iconset"
cp macOS/Info.plist "$contents/"
cp -R macOS/*.lproj macOS/OpenAIIcons "$contents/Resources/"
cp SKILL.md LICENSE requirements.txt "$skill/"
cp scripts/*.py scripts/LICENSE.animate-shots "$skill/scripts/"
cp -R references assets skills "$skill/"
find "$skill/skills" -name __pycache__ -type d -prune -exec rm -rf {} +
cinema="$skill/skills/danru-cinema/assets"
xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" "$cinema/lens.swift" -o "$cinema/DanruLens"
codesign --force --sign - "$cinema/DanruLens"
python="$(command -v python3)"
if [[ -x .venv/bin/python3 ]]; then python="$PWD/.venv/bin/python3"; fi
printf '%s\n' "$python" > "$skill/interpreter"
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  macOS/*.swift -o "$contents/MacOS/Danru"
xcrun swiftc -swift-version 5 -parse-as-library macOS/tools/Icon.swift -o "$tmp/icon"
"$tmp/icon" "$tmp/Danru.iconset" "$contents/Resources/Opening.png"
iconutil -c icns "$tmp/Danru.iconset" -o "$contents/Resources/Danru.icns"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$out/Danru.app" ]]; then mv "$out/Danru.app" "$tmp/old.app"; fi
mv "$app" "$out/"
printf 'Built %s\n' "$out/Danru.app"

#!/bin/bash
# Run from a checkout after macOS/build.sh. No GUI, login, or user film library.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/.build/Danru.app"
contents="$app/Contents"
resources="$contents/Resources"
skill="$resources/DirectorSKILL"

plutil -lint "$contents/Info.plist"
for key in CFBundleName CFBundleDisplayName CFBundleExecutable CFBundleIconFile; do
  test "$(plutil -extract "$key" raw "$contents/Info.plist")" = Danru
done
for locale in en zh-Hans zh-Hant; do
  strings="$resources/$locale.lproj/InfoPlist.strings"
  name=淡入
  if [[ "$locale" == en ]]; then name=Danru; fi
  for key in CFBundleName CFBundleDisplayName; do
    test "$(plutil -extract "$key" raw "$strings")" = "$name"
  done
done
test -x "$contents/MacOS/Danru"
test -s "$resources/Danru.icns"
test -s "$resources/Opening.png"
diff -qr macOS/OpenAIIcons "$resources/OpenAIIcons"
for file in SKILL.md scripts/*.py references/local-production.md scripts/LICENSE.animate-shots assets/pond.mp4; do
  cmp "$file" "$skill/$file"
done
cinema="$skill/skills/danru-cinema"
diff -qr -x DanruLens -x __pycache__ skills/danru-cinema "$cinema"
test -x "$cinema/assets/DanruLens"
codesign --verify --strict --verbose=2 "$cinema/assets/DanruLens"

# Use the interpreter recorded by the builder and protect the signed resources
# from bytecode writes in both the test process and its worker subprocesses.
interpreter="$(cat "$skill/interpreter")"
export DIRECTOR_TEST_ROOT="$skill" PYTHONDONTWRITEBYTECODE=1
(cd tests && "$interpreter" -m unittest -v test_desktop test_production4k)
codesign --verify --deep --strict --verbose=2 "$app"

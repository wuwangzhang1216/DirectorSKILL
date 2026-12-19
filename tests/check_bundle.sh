#!/bin/bash
# Run from a checkout after macOS/build.sh. No GUI, login, or user film library.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/.build/Director.app"
contents="$app/Contents"
resources="$contents/Resources"
skill="$resources/DirectorSKILL"

plutil -lint "$contents/Info.plist"
test -x "$contents/MacOS/Director"
test -s "$resources/Director.icns"
for file in SKILL.md references/local-production.md scripts/LICENSE.animate-shots assets/pond.mp4; do
  cmp "$file" "$skill/$file"
done

# Use the interpreter recorded by the builder and protect the signed resources
# from bytecode writes in both the test process and its worker subprocesses.
interpreter="$(cat "$skill/interpreter")"
export DIRECTOR_TEST_ROOT="$skill" PYTHONDONTWRITEBYTECODE=1
(cd tests && "$interpreter" -m unittest -v test_desktop)
codesign --verify --deep --strict --verbose=2 "$app"

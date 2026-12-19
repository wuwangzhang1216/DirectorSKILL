#!/bin/sh
# Double-click from Finder after installing the dependencies.
set -eu
cd "$(dirname "$0")"
export PATH="$PWD/.venv/bin:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$PATH"
exec python3 scripts/workbench.py --open

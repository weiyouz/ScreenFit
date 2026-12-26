#!/bin/sh
# Exercise the web calculator, the optional local queue, and (on macOS) the Swift import path.
set -eu
cd "$(dirname "$0")/.."
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT
python3 scripts/build-library.py --check
node website/test-home.mjs
export SCREENFIT_TEST_PRESETS="$sandbox/presets.jsonl"
node website/test-library.mjs --profiles > "$SCREENFIT_TEST_PRESETS"
python3 tests/test_community.py -v
if [ "$(uname -s)" = Darwin ]; then
    swiftc -parse-as-library tests/website-main.swift -o "$sandbox/site-tests"
    "$sandbox/site-tests" "${SCREENFIT_TEST_SITE:-$PWD/website}"
    ./scripts/test-dashboard.sh
fi

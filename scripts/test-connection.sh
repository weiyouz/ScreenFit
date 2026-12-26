#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc Sources/UUDisplay/{UUConnectionState,Config,Log}.swift tests/connection-main.swift -o "$TEST_DIR/connection-tests"
"$TEST_DIR/connection-tests"
swiftc Sources/UUDisplay/{UUConnectionState,UUMonitor}.swift tests/monitor-main.swift -o "$TEST_DIR/monitor-tests"
"$TEST_DIR/monitor-tests"
swiftc Sources/UUDisplay/WindowInput.swift tests/window-main.swift -o "$TEST_DIR/input-tests"
"$TEST_DIR/input-tests"
swiftc Sources/UUDisplay/Watchdog.swift tests/guard-main.swift -o "$TEST_DIR/guard-tests"
"$TEST_DIR/guard-tests"

#!/bin/zsh
# 使用真实的协调器、设备识别状态机和屏幕执行器，在替代的内存设备上运行。
set -eu
cd "$(dirname "$0")/.."
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT
sed '/^final class ConfigStore/,$d' Sources/UUDisplay/Config.swift > "$sandbox/Types.swift"
sed -e '/^import AppKit/d' -e 's/NSRunningApplication/FakeApplication/g' -e 's/CGDisplayCopyDisplayMode/mockMode/g' Sources/UUDisplay/Coordinator.swift > "$sandbox/Coordinator.swift"
sed -e '/^import CGVirtualDisplayBridge/d' -e 's/CGVirtualDisplay/FakeVirtualDisplay/g' \
    -e 's/CGMainDisplayID/mockMainID/g' -e 's/CGDisplayCopyDisplayMode/mockMode/g' \
    -e 's/DispatchQueue(label: "uudisplay.display-config")/DispatchQueue.main/' \
    Sources/UUDisplay/DisplayManager.swift > "$sandbox/DisplayManager.swift"
if grep -E 'CG(VirtualDisplay|ConfigureDisplay|GetOnlineDisplay|DisplaySet|CompleteDisplay|BeginDisplay)' "$sandbox/DisplayManager.swift" | grep -v '//'; then
    echo "发现未替换的系统显示操作，已停止测试"
    exit 1
fi
export SCREENFIT_TEST_UI="$PWD/Sources/UUDisplay/UI"
swiftc -D SCREENFIT_TESTS "$sandbox"/*.swift Sources/UUDisplay/{Localization,UUConnectionState,DisplayTopology,LegacyDisplay,PhysicalDisplays}.swift tests/{memory-hardware,desktop-simulation,preview-simulation,topology}.swift -o "$sandbox/desktop-tests"
mkdir "$sandbox/fixtures"
"$sandbox/desktop-tests" "$sandbox/fixtures" --topology
if [[ "${1:-}" != "--quick" ]]; then
    mkdir "$sandbox/trial"
    "$sandbox/desktop-tests" "$sandbox/trial" --trial
    if [[ "${1:-}" != "--trial" ]]; then
        "$sandbox/desktop-tests" "$sandbox"
    fi
fi

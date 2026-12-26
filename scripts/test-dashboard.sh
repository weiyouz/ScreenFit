#!/bin/zsh
# Operate only on a temporary directory and synthetic services. No live display APIs are changed.
set -euo pipefail
cd "$(dirname "$0")/.."
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/Home/Library/Preferences"
sed '/^final class ConfigStore/,$d' Sources/UUDisplay/Config.swift > "$sandbox/Types.swift"
if [[ "${SCREENFIT_SITE_EXAMPLES:-}" == "1" ]]; then
    # A fixed refresh rate keeps sample images independent of the developer's monitor.
    sed 's/let currentHz = c.display.screenID.flatMap.*/let currentHz: Double? = 60/' Sources/UUDisplay/DashboardService.swift > "$sandbox/DashboardService.swift"
else
    cp Sources/UUDisplay/DashboardService.swift "$sandbox/DashboardService.swift"
fi
swiftc -D SCREENFIT_TESTS -parse-as-library "$sandbox/Types.swift" Sources/UUDisplay/{Localization,DisplayTopology,DisplayLibrary,ProfileArchive,DashboardData,SettingsWindow}.swift "$sandbox/DashboardService.swift" \
    tests/dashboard-main.swift -o "$sandbox/dashboard-test"
target="${UU_UI_TEST_DIR:-$PWD/Sources/UUDisplay/UI}"
args=("$sandbox" "$target")
if [[ -n "${UU_UI_SNAPSHOTS:-}" ]]; then
    mkdir -p "$UU_UI_SNAPSHOTS"
    args+=("$UU_UI_SNAPSHOTS")
fi
SCREENFIT_TEST_UI="$target" CFFIXED_USER_HOME="$sandbox/Home" HOME="$sandbox/Home" "$sandbox/dashboard-test" "${args[@]}"

#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product ScreenFit
bin="$(swift build -c release --show-bin-path)/ScreenFit"
destination="dist/ScreenFit.app"
mkdir -p dist build
tmp="$(mktemp -d "$PWD/build/staging.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/ScreenFit.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift scripts/make-icon.swift "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
plutil -lint scripts/Info.plist
cp scripts/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
# Ship runtime resources only. Local profile exports and snapshots do not belong in the bundle.
ui="$app/Contents/Resources/UI"
mkdir -p "$ui/locales"
cp -X Sources/UUDisplay/UI/{index.html,style.css,catalog.json,app.js,art.js,components.js,editor.js,fit-math.js,library.js,locale.js,views.js} "$ui/"
cp -X Sources/UUDisplay/UI/locales/*.json "$ui/locales/"
swift scripts/validate-locales.swift "$app/Contents/Resources"
test -s "$app/Contents/Resources/UI/index.html"
cp "$bin" "$app/Contents/MacOS/ScreenFit"
strip -S -x "$app/Contents/MacOS/ScreenFit"
identifier="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
codesign --force --sign - --identifier "$identifier" "$app"
codesign --verify --strict --verbose=2 "$app"
if [[ -d "$destination" ]]; then
  mv "$destination" "$tmp/previous.app"
fi
mv "$app" "$destination"
echo "已生成 $destination"

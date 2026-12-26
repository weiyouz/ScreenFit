#!/bin/zsh
# Local preview for Apple silicon. No installation, login item, network upload or release.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
app="dist/ScreenFit.app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="ScreenFit-$version-AppleSilicon"
if [[ "$(lipo -archs "$app/Contents/MacOS/ScreenFit")" != "arm64" ]]; then
    echo "The preview package is for Apple silicon. Run scripts/build.sh for other local builds." >&2
    exit 1
fi
if plutil -extract UUProfileFolder raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
    echo "Remove the private profile path from Info.plist before packaging." >&2
    exit 1
fi
grep -Fq ">$version" 安装说明.html || { echo "Update the version in 安装说明.html" >&2; exit 1; }
stage="$(mktemp -d "$PWD/build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/$name"
ditto --norsrc "$app" "$stage/$name/ScreenFit.app"
cp -X LICENSE 安装说明.html docs/Getting-Started.txt scripts/恢复原屏.command "$stage/$name/"
ditto -c -k --norsrc --keepParent "$stage/$name" "$stage/$name.zip"
ditto -x -k "$stage/$name.zip" "$stage/check"
unpacked="$stage/check/$name"
codesign --verify --strict --verbose=2 "$unpacked/ScreenFit.app"
test -x "$unpacked/恢复原屏.command"
cmp "$app/Contents/MacOS/ScreenFit" "$unpacked/ScreenFit.app/Contents/MacOS/ScreenFit"
mv -f "$stage/$name.zip" dist/
cd dist
shasum -a 256 "$name.zip" > "$name.zip.sha256"
cat "$name.zip.sha256"

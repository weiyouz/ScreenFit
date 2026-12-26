#!/bin/zsh
set -eu
exe="/Applications/ScreenFit.app/Contents/MacOS/ScreenFit"
if [[ ! -x "$exe" ]]; then
  echo "请确认「ScreenFit.app」已安装在应用程序文件夹。"
  exit 1
fi
"$exe" --recover

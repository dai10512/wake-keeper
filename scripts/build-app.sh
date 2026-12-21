#!/bin/zsh
# WakeKeeper.app を組み立てる。
#   scripts/build-app.sh            build/WakeKeeper.app を作る
#   scripts/build-app.sh --install  作ったあと ~/Applications/ に置く（動いていれば止めて入れ替える）
# 署名は ad-hoc（自分の Mac だけで使う）。
set -euo pipefail

root=${0:A:h:h}
cd "$root"

swift build -c release --product WakeKeeperApp
bin=$(swift build -c release --show-bin-path)/WakeKeeperApp

app=build/WakeKeeper.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/WakeKeeper"
cp scripts/Info.plist "$app/Contents/Info.plist"
cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"   # 作り直しは swift scripts/make-icon.swift
codesign --force --sign - "$app"
codesign --verify --strict "$app"
print "作成: $root/$app"

if [[ ${1:-} == --install ]]; then
  dest=~/Applications/WakeKeeper.app
  mkdir -p ~/Applications
  pkill -x WakeKeeper || true
  rm -rf "$dest"
  cp -R "$app" "$dest"
  print "配置: $dest（起動は open \"$dest\"）"
fi

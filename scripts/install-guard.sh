#!/bin/zsh
# Claude Code のフック wake-guard を作って ~/.local/bin/ に置く。
#   scripts/install-guard.sh
# settings.json への登録は手で行う（README の「Claude Code のフック」）。
set -euo pipefail

root=${0:A:h:h}
cd "$root"

swift build -c release --product wake-guard
bin=$(swift build -c release --show-bin-path)/wake-guard

dest=~/.local/bin/wake-guard
mkdir -p ~/.local/bin
cp "$bin" "$dest"
codesign --force --sign - "$dest"
print "配置: $dest"
"$dest" status

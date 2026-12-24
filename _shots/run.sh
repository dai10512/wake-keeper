set -x
export SHOT_DIR=$PWD/_shots
cp _shots/Common.swift _shots/Main.swift Sources/WakeKeeperApp/
sed -i '' 's/^@main$//' Sources/WakeKeeperApp/App.swift
scripts/build-app.sh 2>&1 | tail -20
perl -e 'alarm 60; exec @ARGV' build/WakeKeeper.app/Contents/MacOS/WakeKeeper
git checkout -- Sources; rm -f Sources/WakeKeeperApp/{Common,Main}.swift
# 本物のアプリをメニューバーから開く
scripts/build-app.sh 2>&1 | tail -3
open build/WakeKeeper.app; sleep 6
osascript -e 'tell application "System Events" to tell process "WakeKeeper" to click menu bar item 1 of menu bar 2'; sleep 2
screencapture -x _shots/menu_full.png
osascript -e 'tell application "System Events" to tell process "WakeKeeper" to get {position, size} of every window'
ls -la _shots

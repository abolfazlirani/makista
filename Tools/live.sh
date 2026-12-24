#!/bin/zsh
# Installs the fresh build, runs the live test from it (it uses the pointer and keys for half a minute), then starts Makista again.
D=/private/tmp/makista-build; APP=/Applications/Makista.app; NEW=$D/Build/Products/Debug/Makista.app
# By its place, not its identifier: test runs of other builds share that.
osascript -e "tell application \"$APP\" to quit" >/dev/null 2>&1
for i in {1..15}; do pgrep -f "^$APP/Contents/MacOS/Makista$" >/dev/null || break; sleep 1; done
[ "$(defaults read $APP/Contents/Info CFBundleIdentifier)" = app.makista.Makista ] || exit 9
rsync -a --delete "$NEW/" "$APP/"; codesign --verify --strict $APP || exit 8
rm -f $D/live.log; open -n $APP --args --livetest $D/live.log "$@"
for i in {1..80}; do sleep 1; pgrep -x Makista >/dev/null || break; done
grep -v ^PASS $D/live.log; echo "passed: $(grep -c ^PASS $D/live.log)"
open -g $APP

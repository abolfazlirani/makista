#!/bin/zsh
# Puts the fresh build in Applications and starts it. Makista is asked to quit, so it saves and tidies up first.
APP=/Applications/Makista.app; NEW=/private/tmp/makista-build/Build/Products/Debug/Makista.app
[ "$(defaults read $APP/Contents/Info CFBundleIdentifier)" = app.makista.Makista ] || exit 9
R() { pgrep -f "^$APP/Contents/MacOS/Makista$" >/dev/null }
# By its place, not its identifier: test runs of other builds share that.
osascript -e "tell application \"$APP\" to quit" >/dev/null 2>&1
for i in {1..15}; do R || break; sleep 1; done
R && { echo "Makista is still running; not replaced"; exit 1 }
rsync -a --delete "$NEW/" "$APP/" && codesign --verify --strict $APP && open -g $APP; sleep 3; R && echo installed

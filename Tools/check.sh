#!/bin/zsh
# Runs every check that needs neither the pointer nor the permission, all at once, in temporary folders.
# Usage: check.sh [derived data folder]
B=${1:-/private/tmp/makista-build}; X=$B/Build/Products/Debug/Makista.app/Contents/MacOS/Makista; H=$B/emptyhome; mkdir -p $H
K="${0:A:h}/../MakistaKit"
$X --docktest --snapshot $B/dock > $B/dock.log 2>&1 &
CFFIXED_USER_HOME=$H $X --snapshot $B/island --island shell > $B/ishell.log 2>&1 &
CFFIXED_USER_HOME=$H $X --snapshot $B/island --island work > $B/iwork.log 2>&1 &
CFFIXED_USER_HOME=$H $X --snapshot $B/windows --windows logic > $B/windows.log 2>&1 &
CFFIXED_USER_HOME=$H $X --snapshot $B/menubar --menubar logic > $B/menubar.log 2>&1 &
CFFIXED_USER_HOME=$H $X --snapshot $B/wake --wake > $B/wake.log 2>&1 &
$X --snapshot $B/win --window > $B/window.log 2>&1 &
MK_WIDGETS=check $X --snapshot $B/w --widgets > $B/wcheck.log 2>&1 &
(cd $K && swift build --build-tests 2>&1 | grep -E "error:"; swift test --skip-build 2>&1 | grep -E "✘|Test run") > $B/kit.log 2>&1 &
# The App Store edition is made from a copy in one language. What keeps it from being made shows here at once.
(rm -rf $B/edition; python3 "${0:A:h}/edition.py" copy $B/edition && echo "edition can be made" || echo "FAIL edition") > $B/edition.log 2>&1 &
wait
for l in edition dock ishell iwork windows menubar wake window wcheck kit; do echo "== $l"; grep -iE "FAIL|✘|error:|took too long" $B/$l.log | cut -c1-250; tail -1 $B/$l.log | cut -c1-200; done

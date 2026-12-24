#!/bin/zsh
# Builds the Debug app and prints only the errors. Usage: build.sh [derived data folder]
cd "${0:A:h}/.."; D=${1:-/private/tmp/makista-build}; mkdir -p $D; T=$SECONDS
xcodebuild -project Makista.xcodeproj -scheme Makista -configuration Debug -derivedDataPath $D -jobs 4 build -quiet > $D/log.txt 2>&1; C=$?
grep -E "error:" $D/log.txt | sort -u | sed "s|$PWD/||" | cut -c1-260 | head -60
echo "build exit $C in $((SECONDS-T))s"; exit $C

#!/bin/zsh
# Counts the App Store texts against Apple's limits, sees that they and the names of the pictures are in English only, and looks at the size of the pictures.
EDITION=${0:A:h}/edition.py; cd "${0:A:h}/../Docs/store"
python3 - <<'P'
import re, sys
text, bad = open('listing.md', encoding='utf8').read(), 0
for name, limit, body in re.findall(r'## ([^\n]+)\n\n<!-- max (\d+) -->\n```text\n(.*?)\n```', text, re.S):
    bad += len(body) > int(limit); print(f"{'ok  ' if len(body) <= int(limit) else 'LONG'} {name}: {len(body)} of {limit}")
sys.exit(bad > 0)
P
R=$?
python3 "$EDITION" texts *.md || R=1
for f in screenshots/*(N); do [[ $f == screenshots/en-<->.png ]] || { echo "NOT ENGLISH $f"; R=1 }; done
for f in screenshots/*.png; do [ "$(sips -g pixelWidth -g pixelHeight -g hasAlpha $f | awk 'NR>1{printf "%s ",$2}')" = "2880 1800 no " ] || { echo "WRONG SIZE $f"; R=1 }; done
echo "$(ls screenshots/*.png | wc -l | tr -d ' ') pictures"; exit $R

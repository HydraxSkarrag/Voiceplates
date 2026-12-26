#!/bin/zsh
# Renders discord-icon.png (square) and ../AppIcon.icns (rounded macOS tile) with headless Chrome.
set -euo pipefail
cd "${0:A:h}"
work=$(mktemp -d)
trap 'command rm -rf "$work"' EXIT
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
cp knot.png "$work/"
for kind in square tile; do
  python3 make_icon.py $kind > "$work/$kind.html"
  "$chrome" --headless=new --user-data-dir="$work/profile-$kind" --no-first-run --hide-scrollbars \
    --default-background-color=00000000 --window-size=1024,1024 --screenshot="$work/$kind.png" \
    "file://$work/$kind.html" >/dev/null 2>&1 &
  pids+=($!)
done
# Chrome sometimes keeps running after the screenshot, so wait for the files, not for Chrome
for i in {1..100}; do [[ -s "$work/square.png" && -s "$work/tile.png" ]] && break; sleep 0.2; done
sleep 0.5; kill $pids 2>/dev/null || true
cp "$work/square.png" discord-icon.png
set="$work/AppIcon.iconset"; mkdir "$set"
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/tile.png" --out "$set/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$work/tile.png" --out "$set/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$set" -o ../AppIcon.icns

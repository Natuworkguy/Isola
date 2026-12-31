#!/bin/bash
# shoot.sh <built binary> <out folder>: runs the island through its states in each look, filming the screen.
set -uo pipefail
APP="$1"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT"
ID=com.natuworkguy.isola
for LOOK in ${LOOKS:-attached floating notch}; do
    defaults delete $ID >/dev/null 2>&1
    for KEY in live.headphones live.privacy live.downloads live.screenshots live.calendar live.focus live.clockApp live.hideSystemHUD live.tv checkUpdates live.calls tool.ring tool.capture tool.dictate tool.snap live.network live.vpn live.drives lockScreen; do defaults write $ID "$KEY" -bool false; done
    defaults write $ID onboarded -bool true
    [ -n "${MATERIAL:-}" ] && defaults write $ID material -string "$MATERIAL"
    case $LOOK in attached) defaults write $ID style -string notch;; floating) defaults write $ID style -string floating;; notch) defaults write $ID style -string notch;; esac
    screencapture -x -v -V 62 "$OUT/$LOOK.mov" > "$OUT/$LOOK-rec.log" 2>&1 &
    REC=$!
    ISOLA_DEMO="$OUT" ISOLA_LOOK=$LOOK ISOLA_ASSETS="$HERE" "$APP" 2> "$OUT/$LOOK.log" &
    PID=$!
    ( sleep 90; kill $PID 2>/dev/null ) & 
    wait $PID; echo "$LOOK exit $?" | tee -a "$OUT/$LOOK.log"
    wait $REC
done
cp ~/Library/Logs/DiagnosticReports/Isola* "$OUT/" 2>/dev/null
ls -la "$OUT"

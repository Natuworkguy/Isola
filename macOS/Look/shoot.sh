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
    screencapture -x -v -V 66 "$OUT/$LOOK.mov" > "$OUT/$LOOK-rec.log" 2>&1 &
    REC=$!
    ISOLA_DEMO="$OUT" ISOLA_LOOK=$LOOK ISOLA_ASSETS="$HERE" "$APP" 2> "$OUT/$LOOK.log" &
    PID=$!
    ( sleep 80; if kill -0 $PID 2>/dev/null; then sample $PID 2 -file "$OUT/$LOOK-sample.log" >/dev/null 2>&1; kill -9 $PID; fi; sleep 4; kill -INT $REC 2>/dev/null; sleep 4; kill -9 $REC 2>/dev/null ) >/dev/null 2>&1 &
    top -l 3 -s 15 -n 8 -o cpu -stats pid,command,cpu,mem > "$OUT/$LOOK-top.log" 2>&1 &
    wait $PID; echo "$LOOK exit $?" | tee -a "$OUT/$LOOK.log"
    wait $REC
done
cp ~/Library/Logs/DiagnosticReports/Isola* "$OUT/" 2>/dev/null
ls -la "$OUT"

#!/bin/bash
# hand.sh <pictures> <branch> <number>: small copies of the pictures, on a branch of their own.
set -uo pipefail
IN="$1"; BRANCH="$2"; TO=/tmp/hand; rm -rf $TO; mkdir -p $TO; cd "$IN" || exit 1
which ffmpeg >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg >/dev/null 2>&1
for f in *.png; do [ -f "$f" ] && sips -s format jpeg -s formatOptions 88 "$f" --out "$TO/${f%.png}.jpg" >/dev/null; done
for f in *.mov; do
    [ -f "$f" ] || continue
    ffprobe -v error -show_entries stream=width,height,r_frame_rate,avg_frame_rate,nb_frames,duration,start_time -of csv "$f" > "$TO/${f%.mov}.probe" 2>&1
    W=$(ffprobe -v error -select_streams v -show_entries stream=width -of csv=p=0 "$f"); S=$(python3 -c "print(760*$W//${POINTS:-1920}//2*2, 350*$W//${POINTS:-1920}//2*2)")
    set -- $S
    ffmpeg -v error -y -i "$f" -vf "crop=$1:$2:(iw-$1)/2:0" -an -c:v libx264 -crf 24 -preset fast -pix_fmt yuv420p "$TO/${f%.mov}.mp4"
done
cp *.log *.ips $TO/ 2>/dev/null
cd "$GITHUB_WORKSPACE" && git config user.name "Nathan C." && git config user.email "149914029+Natuworkguy@users.noreply.github.com"
rm -rf /tmp/tree && git worktree prune
if git fetch -q origin "$BRANCH" 2>/dev/null; then git worktree add -q --detach /tmp/tree FETCH_HEAD; else git worktree add -q --detach /tmp/tree; (cd /tmp/tree && git checkout -q --orphan "$BRANCH-new" && git rm -rfq .); fi
cd /tmp/tree && rm -rf ./* && cp $TO/* . && git add -A && git commit -qm "Pictures of the island" && git push -q origin "HEAD:refs/heads/$BRANCH"
ls -la

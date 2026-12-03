#!/bin/sh
# 文字起こしを裏で始めて、すぐに戻る。
# 画面に出る内容（確定した発話、エラー）は current.log に書き、follow.sh がそれを読む。
dir="${MEETING_LISTEN_DIR:-$HOME/.local/share/meeting-listen}"
mkdir -p "$dir/transcripts"
if pgrep -x meeting-listen >/dev/null; then
    echo "すでに文字起こしが動いています（止めるには stop.sh）" >&2
    exit 1
fi
: > "$dir/current.log"
echo 0 > "$dir/current.offset"
out="$dir/transcripts/$(date +%Y%m%d-%H%M%S).jsonl"
nohup "$(dirname "$0")/meeting-listen" --out "$out" "$@" >> "$dir/current.log" 2>&1 &
echo "文字起こしを始めました: $out"

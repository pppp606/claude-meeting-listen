#!/bin/sh
# current.log に追記された行を、1行ずつ標準出力に流す（Claude Code の Monitor で読む）。
# 読んだ行数を current.offset に残すので、Monitor を張り直しても続きから読める。
dir="${MEETING_LISTEN_DIR:-$HOME/.local/share/meeting-listen}"
log="$dir/current.log"
state="$dir/current.offset"
n=$(cat "$state" 2>/dev/null || echo 0)
tail -n "+$((n + 1))" -F "$log" 2>/dev/null | while IFS= read -r line; do
    n=$((n + 1))
    echo "$n" > "$state"
    printf '%s\n' "$line"
done

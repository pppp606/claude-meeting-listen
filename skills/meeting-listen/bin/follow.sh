#!/bin/sh
# Streams lines appended to current.log to stdout, one at a time (read by Claude Code's Monitor tool).
# The number of lines already read is kept in current.offset, so a re-armed Monitor resumes where it left off.
dir="${MEETING_LISTEN_DIR:-$HOME/.local/share/meeting-listen}"
log="$dir/current.log"
state="$dir/current.offset"
n=$(cat "$state" 2>/dev/null || echo 0)
tail -n "+$((n + 1))" -F "$log" 2>/dev/null | while IFS= read -r line; do
    n=$((n + 1))
    echo "$n" > "$state"
    printf '%s\n' "$line"
done

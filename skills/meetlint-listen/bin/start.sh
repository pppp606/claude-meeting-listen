#!/bin/sh
# Starts the transcriber in the background and returns immediately.
# Its output (finalized utterances and errors) goes to current.log, which follow.sh reads.
# Extra arguments are passed to meetlint-listen (for example: --locale en-US).
dir="${MEETLINT_DIR:-$HOME/.local/share/meetlint}"
mkdir -p "$dir/transcripts"
if pgrep -x meetlint-listen >/dev/null; then
    echo "Error: the transcriber is already running (stop it with stop.sh)" >&2
    exit 1
fi
: > "$dir/current.log"
echo 0 > "$dir/current.offset"
echo 0 > "$dir/current.sent"
out="$dir/transcripts/$(date +%Y%m%d-%H%M%S).jsonl"
nohup "$(dirname "$0")/meetlint-listen" --out "$out" "$@" >> "$dir/current.log" 2>&1 &
echo "Transcription started: $out"

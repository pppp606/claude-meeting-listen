#!/bin/sh
# Starts the transcriber in the background and returns immediately.
# Its output (finalized utterances and errors) goes to current.log, which follow.sh reads.
# Extra arguments are passed to meetlint-listen (for example: --locale en-US).
# The transcriber is meetlint-listen beside this script, or MEETLINT_LISTEN (Meetlint.app runs the one in its bundle).
umask 077   # what the meeting says is for this user only
dir="${MEETLINT_DIR:-$HOME/.local/share/meetlint}"
mkdir -p "$dir/transcripts"
chmod 700 "$dir" "$dir/transcripts" 2>/dev/null
for argument in "$@"; do
    case "$argument" in
        --out|--out=*)
            echo "Error: start.sh chooses the output file itself" >&2
            exit 2
            ;;
    esac
done
if pgrep -u "$(id -u)" -x meetlint-listen >/dev/null; then
    echo "Error: the transcriber is already running (stop it with stop.sh)" >&2
    exit 1
fi
: > "$dir/current.log"
echo 0 > "$dir/current.offset"
echo 0 > "$dir/current.sent"
out="$dir/transcripts/$(date +%Y%m%d-%H%M%S).jsonl"
nohup "${MEETLINT_LISTEN:-$(dirname "$0")/meetlint-listen}" --out "$out" "$@" >> "$dir/current.log" 2>&1 &
echo "Transcription started: $out"

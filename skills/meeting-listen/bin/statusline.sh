#!/bin/bash
# Status line for Claude Code: shows "🔴 REC 12m · mic+Mac" while the transcriber is running, and nothing otherwise.
# Whether it is running is decided by the process itself, not by start.sh or stop.sh having been called.
#
# To keep a status line you already have, put its command in MEETING_LISTEN_STATUSLINE_NEXT: it gets the same stdin,
# and its output follows the recording indicator ("🔴 REC 12m · <your status line>").
#
# Claude Code runs this often, so it only calls pgrep and reads a few lines of current.log.
dir="${MEETING_LISTEN_DIR:-$HOME/.local/share/meeting-listen}"
log="$dir/current.log"

input=$(cat)   # session JSON from Claude Code, passed on to MEETING_LISTEN_STATUSLINE_NEXT

rec=""
if pgrep -x meeting-listen >/dev/null 2>&1; then
    rec="🔴 REC"
    # Elapsed time, from the transcript file name (transcripts/YYYYmmdd-HHMMSS.jsonl) in the "Output:" line
    started=$(grep -m 1 '^Output: ' "$log" 2>/dev/null | sed -n 's|.*/\([0-9]\{8\}-[0-9]\{6\}\)\.jsonl.*|\1|p')
    if [ -n "$started" ]; then
        start_epoch=$(date -j -f '%Y%m%d-%H%M%S' "$started" +%s 2>/dev/null)
        if [ -n "$start_epoch" ]; then
            minutes=$(( ($(date +%s) - start_epoch) / 60 ))
            if [ "$minutes" -ge 60 ]; then
                rec="$rec $((minutes / 60))h$(printf '%02d' $((minutes % 60)))m"
            elif [ "$minutes" -ge 0 ]; then
                rec="$rec ${minutes}m"
            fi
        fi
    fi
    # What is being captured
    if grep -q -m 1 '^Microphone: on' "$log" 2>/dev/null; then
        rec="$rec · mic+Mac"
    elif grep -q -m 1 -E '^Microphone: off|^Warning: (no Microphone permission|cannot read the microphone)' "$log" 2>/dev/null; then
        rec="$rec · Mac only"
    fi
fi

next=""
if [ -n "${MEETING_LISTEN_STATUSLINE_NEXT-}" ]; then
    next=$(printf '%s' "$input" | sh -c "$MEETING_LISTEN_STATUSLINE_NEXT")
fi

if [ -n "$rec" ] && [ -n "$next" ]; then
    printf '%s · %s\n' "$rec" "$next"
elif [ -n "$rec" ]; then
    printf '%s\n' "$rec"
elif [ -n "$next" ]; then
    printf '%s\n' "$next"
fi

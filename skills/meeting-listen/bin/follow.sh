#!/bin/bash
# Streams lines appended to current.log to stdout (read by Claude Code's Monitor tool).
# Utterances are held back and delivered together, at most once per interval, so that Claude Code
# runs once per batch instead of once per utterance.
#
# Usage: follow.sh [--interval <seconds>] [--trigger <regex>]
#   --interval  How long to collect utterances before delivering them. Default: 30. 0 delivers every line at once.
#   --trigger   Extended regex. A "me" utterance that matches is delivered immediately, with everything held back so far.
#
# Lines that are not utterances (startup messages, warnings, errors, the final "Stopped." line) are delivered immediately.
# The number of delivered lines is kept in current.offset, so a re-armed Monitor resumes where it left off
# and nothing held back is lost.
interval=30
trigger=""
while [ $# -gt 0 ]; do
    case "$1" in
        --interval) interval="$2"; shift 2 ;;
        --trigger) trigger="$2"; shift 2 ;;
        *) echo "Error: unknown argument: $1" >&2; exit 1 ;;
    esac
done

dir="${MEETING_LISTEN_DIR:-$HOME/.local/share/meeting-listen}"
log="$dir/current.log"
state="$dir/current.offset"
delivered=$(cat "$state" 2>/dev/null || echo 0)

held=()
first=0   # when the oldest held line was read

flush() {
    [ ${#held[@]} -eq 0 ] && return
    printf '%s\n' "${held[@]}"
    delivered=$((delivered + ${#held[@]}))
    echo "$delivered" > "$state"
    held=()
}

# The bash that ships with macOS cannot tell a read timeout from the end of input. A timeout takes a second,
# the end of input fails at once, so several failures within the same second mean that tail has ended.
failures=0
last=-1

tail -n "+$((delivered + 1))" -F "$log" 2>/dev/null | while true; do
    if IFS= read -r -t 1 line; then
        failures=0
        [ ${#held[@]} -eq 0 ] && first=$SECONDS
        held+=("$line")
        case "$line" in
            "[me "*) [ -n "$trigger" ] && printf '%s' "$line" | grep -Eq -- "$trigger" && flush ;;
            "["*) ;;
            *) flush ;;
        esac
    else
        if [ "$SECONDS" -eq "$last" ]; then failures=$((failures + 1)); else failures=0; fi
        last=$SECONDS
        if [ "$failures" -ge 5 ]; then
            flush
            break
        fi
    fi
    [ ${#held[@]} -gt 0 ] && [ $((SECONDS - first)) -ge "$interval" ] && flush
done

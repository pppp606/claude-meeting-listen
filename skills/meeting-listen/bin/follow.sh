#!/bin/bash
# Streams lines appended to current.log to stdout (read by Claude Code's Monitor tool).
# Utterances are held back and delivered together, at most once per interval, so that Claude Code
# runs once per batch instead of once per utterance.
#
# Usage: follow.sh [--interval <seconds>] [--trigger <regex>] [--default-interval <seconds>] [--default-trigger <regex>]
#   --interval  How long to collect utterances before delivering them. 0 delivers every line at once.
#   --trigger   Extended regex. A "me" utterance that matches is delivered immediately, with everything held back so far.
#
# Each setting is taken from the first of these that is given:
#   1. --interval / --trigger                               what the user asked for when starting the skill
#   2. MEETING_LISTEN_INTERVAL / MEETING_LISTEN_TRIGGER      the user's standing preference (environment variables)
#   3. --default-interval / --default-trigger               the skill's own default
#   4. 30 seconds, no trigger
#
# Lines that are not utterances (startup messages, warnings, errors, the final "Stopped." line) are delivered immediately.
# The number of delivered lines is kept in current.offset, so a re-armed Monitor resumes where it left off
# and nothing held back is lost.
interval="${MEETING_LISTEN_INTERVAL-}"
trigger="${MEETING_LISTEN_TRIGGER-}"
trigger_set="${MEETING_LISTEN_TRIGGER+yes}"   # an empty MEETING_LISTEN_TRIGGER means "no trigger"
explicit_interval=""
explicit_trigger=""
default_interval=30
default_trigger=""
while [ $# -gt 0 ]; do
    case "$1" in
        --interval) explicit_interval="$2"; shift 2 ;;
        --trigger) explicit_trigger="$2"; trigger_set=explicit; shift 2 ;;
        --default-interval) default_interval="$2"; shift 2 ;;
        --default-trigger) default_trigger="$2"; shift 2 ;;
        *) echo "Error: unknown argument: $1"; exit 1 ;;
    esac
done
[ -n "$explicit_interval" ] && interval="$explicit_interval"
[ -z "$interval" ] && interval="$default_interval"
case "$trigger_set" in
    explicit) trigger="$explicit_trigger" ;;
    yes) ;;
    *) trigger="$default_trigger" ;;
esac
case "$interval" in
    ''|*[!0-9]*) echo "Error: the interval must be a whole number of seconds: $interval"; exit 1 ;;
esac
echo "Delivering every $interval seconds${trigger:+, immediately on a \"me\" utterance matching: $trigger}"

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

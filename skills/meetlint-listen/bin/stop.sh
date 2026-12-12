#!/bin/sh
# Stops the transcriber and waits until it has exited.
# On SIGINT it finalizes the utterance in progress and then exits (during setup or the model download it exits at once).
# If it is still running after a while, it is terminated, and killed if that fails too.
if ! pgrep -x meetlint-listen >/dev/null; then
    echo "The transcriber is not running"
    exit 0
fi
pkill -INT -x meetlint-listen

# Waits up to $1 seconds for the process to exit.
wait_exit() {
    deadline=$(($(date +%s) + $1))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        pgrep -x meetlint-listen >/dev/null || return 0
        sleep 0.2
    done
    ! pgrep -x meetlint-listen >/dev/null
}

if wait_exit 15; then
    echo "Transcription stopped"
    exit 0
fi
pkill -TERM -x meetlint-listen
if wait_exit 3; then
    echo "Transcription stopped (it did not exit on SIGINT, so it was terminated; the last utterance may be missing)"
    exit 0
fi
pkill -KILL -x meetlint-listen
if wait_exit 3; then
    echo "Transcription stopped (it did not exit on SIGINT or SIGTERM, so it was killed; the last utterance may be missing)"
    exit 0
fi
echo "Error: the transcriber is still running (pid $(pgrep -x meetlint-listen | tr '\n' ' '))" >&2
exit 1

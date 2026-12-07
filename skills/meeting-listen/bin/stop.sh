#!/bin/sh
# Stops the transcriber and waits until it has exited.
# On SIGINT it finalizes the utterance in progress and then exits. If it is still running after a while
# (for example while it downloads the speech recognition model), it is terminated, and killed if that fails too.
if ! pgrep -x meeting-listen >/dev/null; then
    echo "The transcriber is not running"
    exit 0
fi
pkill -INT -x meeting-listen

# Waits up to $1 seconds for the process to exit.
wait_exit() {
    deadline=$(($(date +%s) + $1))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        pgrep -x meeting-listen >/dev/null || return 0
        sleep 0.2
    done
    ! pgrep -x meeting-listen >/dev/null
}

if wait_exit 15; then
    echo "Transcription stopped"
    exit 0
fi
pkill -TERM -x meeting-listen
if wait_exit 3; then
    echo "Transcription stopped (it did not exit on SIGINT, so it was terminated; the last utterance may be missing)"
    exit 0
fi
pkill -KILL -x meeting-listen
if wait_exit 3; then
    echo "Transcription stopped (it did not exit on SIGINT or SIGTERM, so it was killed; the last utterance may be missing)"
    exit 0
fi
echo "Error: the transcriber is still running (pid $(pgrep -x meeting-listen | tr '\n' ' '))" >&2
exit 1

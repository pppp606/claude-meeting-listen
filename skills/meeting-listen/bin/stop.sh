#!/bin/sh
# Stops the transcriber. On SIGINT it finalizes the utterance in progress and then exits.
if pkill -INT -x meeting-listen; then
    echo "Transcription stopped"
else
    echo "The transcriber is not running"
fi

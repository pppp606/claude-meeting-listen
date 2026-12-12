#!/bin/sh
# The bundle identifier for a binary: io.github.pppp606.meetlint for meetlint, io.github.pppp606.meetlint.listen for
# meetlint-listen.  Usage: scripts/bundle-id.sh <binary name>
case $1 in
  meetlint) echo io.github.pppp606.meetlint ;;
  meetlint-*) echo "io.github.pppp606.meetlint.${1#meetlint-}" ;;
  *) echo "io.github.pppp606.meetlint.$1" ;;
esac

#!/bin/sh
# Runs a read-only git command in one of the repositories the meeting panel lets Claude read.
# The panel's investigating claude may run git only through this script, so that it can read the history of every
# chosen repository (it does not work inside any of them) without being able to change anything.
#
# Usage: repo-git.sh <repository> <subcommand> [arguments]
#   subcommand: log, show, blame, grep, diff, status, ls-files, ls-tree, rev-parse, shortlog, describe
#   The repository must be one of MEETING_PANEL_REPOS (colon-separated), which the panel sets.
repo="$1"
sub="$2"
if [ -z "$repo" ] || [ -z "$sub" ]; then
    echo "Usage: repo-git.sh <repository> <subcommand> [arguments]" >&2
    exit 2
fi
shift 2

real=$(cd "$repo" 2>/dev/null && pwd -P) || { echo "Error: no such directory: $repo" >&2; exit 2; }
allowed=no
old_ifs=$IFS
IFS=:
for dir in $MEETING_PANEL_REPOS; do
    root=$(cd "$dir" 2>/dev/null && pwd -P) || continue
    case "$real/" in "$root"/*) allowed=yes ;; esac
done
IFS=$old_ifs
if [ "$allowed" != yes ]; then
    echo "Error: $repo is not one of the repositories chosen for this meeting" >&2
    exit 2
fi

case "$sub" in
    log|show|blame|grep|diff|status|ls-files|ls-tree|rev-parse|shortlog|describe) ;;
    *)
        echo "Error: only read-only subcommands are allowed: log show blame grep diff status ls-files ls-tree rev-parse shortlog describe" >&2
        exit 2
        ;;
esac
# Options that write files or start other programs.
for argument in "$@"; do
    case "$argument" in
        --output|--output=*|-O*|--open-files-in-pager*|--ext-diff)
            echo "Error: $argument is not allowed" >&2
            exit 2
            ;;
    esac
done

GIT_OPTIONAL_LOCKS=0 exec git -C "$real" --no-pager "$sub" "$@"

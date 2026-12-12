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
    [ -n "$dir" ] || continue   # an empty entry would allow the current directory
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
# Options that write files, start other programs, or read outside the repository. git takes any unambiguous
# abbreviation of a long option (--open for --open-files-in-pager) and bundles short ones (-nO<cmd>), so the long ones
# are refused by their shortest unambiguous start, and any bundle of short options that contains O.
# After --, everything is a path or a revision, which cannot do any of this.
for argument in "$@"; do
    case "$argument" in
        --) break ;;
        --ou*|--op*|--ext*|--textc*|--no-i*|--cont*|--exec*|--upload*|--receive*|--git-dir*|--work-tree*)
            echo "Error: $argument is not allowed" >&2
            exit 2
            ;;
        --*) ;;
        -*O*)
            echo "Error: $argument is not allowed (-O runs a program or reads a file)" >&2
            exit 2
            ;;
    esac
done

# No pager, external diff, textconv or fsmonitor, whatever the repository's or the user's git config says.
GIT_OPTIONAL_LOCKS=0 GIT_PAGER=cat GIT_EXTERNAL_DIFF= GIT_CONFIG_NOSYSTEM=1 exec git -C "$real" --no-pager \
    -c core.pager=cat -c diff.external= -c core.fsmonitor=false -c diff.textconv= "$sub" "$@"

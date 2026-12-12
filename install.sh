#!/bin/sh
# Installs the skills and the binaries as personal Claude Code skills (available from any repository).
# Run from the repository after `make build` (make install does both), or from an unpacked release, which has the
# binaries already built in build/. The transcriber and its scripts live under meetlint-listen; the other skills refer
# to them there. STATUSLINE=no leaves ~/.claude/settings.json alone, except for moving what an install from before the
# rename to Meetlint left there to the new names.
set -e
cd "$(dirname "$0")"
SKILLS_DIR=${SKILLS_DIR:-$HOME/.claude/skills}
DATA_DIR=${MEETLINT_DIR:-$HOME/.local/share/meetlint}
for b in meetlint-listen meetlint; do
  [ -x "build/$b" ] || { echo "build/$b is missing: run make build first" >&2; exit 1; }
done

# Before the rename to Meetlint, the skills were meeting-listen, meeting-issues and meeting-recap, and the data was in
# ~/.local/share/meeting-listen. Move the data (with the paths saved meetings keep to their transcripts) and drop the old skills.
OLD_DATA=$HOME/.local/share/meeting-listen
if pgrep -x meeting-listen >/dev/null || pgrep -x meeting-panel >/dev/null; then
  echo "The old meeting-listen or meeting-panel is running: stop it (and quit the window), then run this again" >&2
  exit 1
fi
if [ -d "$OLD_DATA" ] && [ ! -e "$DATA_DIR" ]; then
  mkdir -p "$(dirname "$DATA_DIR")"
  mv "$OLD_DATA" "$DATA_DIR"
  for f in "$DATA_DIR"/panel-sessions/*.json; do
    if [ -f "$f" ]; then OLD="$OLD_DATA/" NEW="$DATA_DIR/" perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$f"; fi
  done
  echo "Moved $OLD_DATA to $DATA_DIR"
fi
for old in meeting-listen meeting-issues meeting-recap; do
  if [ -d "$SKILLS_DIR/$old" ]; then rm -rf "${SKILLS_DIR:?}/$old"; echo "Removed the old skill $SKILLS_DIR/$old"; fi
done
python3 scripts/statusline-settings.py migrate || true

mkdir -p "$SKILLS_DIR/meetlint-listen/bin" "$SKILLS_DIR/meetlint-issues" "$SKILLS_DIR/meetlint-recap"
cp skills/meetlint-listen/SKILL.md "$SKILLS_DIR/meetlint-listen/"
rm -rf "$SKILLS_DIR/meetlint-listen/vocabulary" "$SKILLS_DIR/meetlint-listen/vocabulary.txt"
cp -R skills/meetlint-listen/vocabulary "$SKILLS_DIR/meetlint-listen/vocabulary"
cp skills/meetlint-listen/bin/*.sh build/meetlint-listen build/meetlint "$SKILLS_DIR/meetlint-listen/bin/"
chmod +x "$SKILLS_DIR/meetlint-listen/bin/"*
cp skills/meetlint-issues/SKILL.md "$SKILLS_DIR/meetlint-issues/SKILL.md"
cp skills/meetlint-recap/SKILL.md skills/meetlint-recap/after-meeting.py "$SKILLS_DIR/meetlint-recap/"
chmod +x "$SKILLS_DIR/meetlint-recap/after-meeting.py"
if [ "${STATUSLINE:-yes}" != no ]; then python3 scripts/statusline-settings.py add || true; fi
echo "Installed into $SKILLS_DIR"

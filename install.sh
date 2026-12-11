#!/bin/sh
# Installs the skills and the binaries as personal Claude Code skills (available from any repository).
# Run from the repository after `make build` (make install does both), or from an unpacked release, which has the
# binaries already built in build/. The transcriber and its scripts live under meeting-listen; the other skills refer
# to them there. STATUSLINE=no leaves ~/.claude/settings.json alone.
set -e
cd "$(dirname "$0")"
SKILLS_DIR=${SKILLS_DIR:-$HOME/.claude/skills}
for b in meeting-listen meeting-panel; do
  [ -x "build/$b" ] || { echo "build/$b is missing: run make build first" >&2; exit 1; }
done
mkdir -p "$SKILLS_DIR/meeting-listen/bin" "$SKILLS_DIR/meeting-issues" "$SKILLS_DIR/meeting-recap"
cp skills/meeting-listen/SKILL.md "$SKILLS_DIR/meeting-listen/"
rm -rf "$SKILLS_DIR/meeting-listen/vocabulary" "$SKILLS_DIR/meeting-listen/vocabulary.txt"
cp -R skills/meeting-listen/vocabulary "$SKILLS_DIR/meeting-listen/vocabulary"
cp skills/meeting-listen/bin/*.sh build/meeting-listen build/meeting-panel "$SKILLS_DIR/meeting-listen/bin/"
chmod +x "$SKILLS_DIR/meeting-listen/bin/"*
cp skills/meeting-issues/SKILL.md "$SKILLS_DIR/meeting-issues/SKILL.md"
cp skills/meeting-recap/SKILL.md skills/meeting-recap/after-meeting.py "$SKILLS_DIR/meeting-recap/"
chmod +x "$SKILLS_DIR/meeting-recap/after-meeting.py"
if [ "${STATUSLINE:-yes}" != no ]; then python3 scripts/statusline-settings.py add || true; fi
echo "Installed into $SKILLS_DIR"

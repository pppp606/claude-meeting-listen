#!/usr/bin/env python3
"""Adds the recording indicator to Claude Code's status line, or takes it away again.

  statusline-settings.py add     run by make install
  statusline-settings.py remove  run by make uninstall
  statusline-settings.py migrate only move settings from before the rename (run by install.sh even with STATUSLINE=no)

Settings left by an install from before the rename to Meetlint (the meeting-listen skill and MEETING_LISTEN_* variables)
are moved to the new names first.

add points "statusLine" in ~/.claude/settings.json at statusline.sh. A status line command that was already set
moves to env.MEETLINT_STATUSLINE_NEXT, so it keeps showing after the indicator. The statusLine as it was is saved,
and remove puts it back. settings.json is backed up before every change.
"""
import json
import os
import shutil
import stat
import sys
import tempfile
import time

HOME = os.path.expanduser("~")
SETTINGS = os.environ.get("CLAUDE_SETTINGS", os.path.join(HOME, ".claude", "settings.json"))
DATA = os.environ.get("MEETLINT_DIR", os.path.join(HOME, ".local", "share", "meetlint"))
SAVED = os.path.join(DATA, "statusline-original.json")
COMMAND = "~/.claude/skills/meetlint-listen/bin/statusline.sh"
NEXT = "MEETLINT_STATUSLINE_NEXT"
OLD_COMMAND = "~/.claude/skills/meeting-listen/bin/statusline.sh"
OLD_PREFIX, PREFIX = "MEETING_LISTEN_", "MEETLINT_"
REFRESH = 5


def load():
    if not os.path.exists(SETTINGS):
        return {}
    with open(SETTINGS, encoding="utf-8") as f:
        try:
            return json.load(f)
        except json.JSONDecodeError as e:
            sys.exit(f"statusline: {SETTINGS} is not valid JSON ({e}); not changing it")


def save(settings):
    if os.path.exists(SETTINGS):
        backup = f"{SETTINGS}.{time.strftime('%Y%m%d-%H%M%S')}.bak"
        shutil.copy2(SETTINGS, backup)
        print(f"statusline: backed up {SETTINGS} to {backup}")
    os.makedirs(os.path.dirname(SETTINGS), exist_ok=True)
    # A temporary file of its own, with the permissions settings.json has (it may hold tokens in env), then renamed.
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(SETTINGS), prefix=".settings.json.")
    if os.path.exists(SETTINGS):
        os.chmod(tmp, stat.S_IMODE(os.stat(SETTINGS).st_mode))
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, SETTINGS)


def migrate(settings):
    """Moves settings from before the rename to the new names. Returns whether anything changed."""
    changed = False
    status_line = settings.get("statusLine")
    if isinstance(status_line, dict) and status_line.get("command") == OLD_COMMAND:
        status_line["command"] = COMMAND
        changed = True
    env = settings.get("env", {})
    for key in [k for k in env if k.startswith(OLD_PREFIX)]:
        new = PREFIX + key[len(OLD_PREFIX):]
        env.setdefault(new, env[key])
        del env[key]
        print(f"statusline: renamed env.{key} to env.{new}")
        changed = True
    return changed


def is_ours(status_line):
    return isinstance(status_line, dict) and status_line.get("command") == COMMAND


def add():
    settings = load()
    migrated = migrate(settings)
    current = settings.get("statusLine")
    if is_ours(current):
        if migrated:
            save(settings)
            print("statusline: moved the status line to the Meetlint skill")
        else:
            print("statusline: already set up")
        return
    if current is not None and (not isinstance(current, dict) or current.get("type") != "command" or not current.get("command")):
        print(f"statusline: {SETTINGS} has a statusLine that is not a command; not changing it. See the README to set it up by hand.")
        return
    os.makedirs(DATA, exist_ok=True)
    with open(SAVED, "w", encoding="utf-8") as f:
        json.dump({"statusLine": current, NEXT: settings.get("env", {}).get(NEXT)}, f, indent=2, ensure_ascii=False)
    if current is None:
        settings["statusLine"] = {"type": "command", "command": COMMAND, "refreshInterval": REFRESH}
        print("statusline: the status line now shows 🔴 REC while Meetlint is transcribing")
    else:
        settings.setdefault("env", {})[NEXT] = current["command"]
        updated = dict(current, command=COMMAND)
        updated.setdefault("refreshInterval", REFRESH)
        settings["statusLine"] = updated
        print(f"statusline: the status line now shows 🔴 REC while Meetlint is transcribing, followed by your own ({current['command']})")
    save(settings)


def remove():
    settings = load()
    migrate(settings)
    if not is_ours(settings.get("statusLine")):
        print("statusline: not set up by Meetlint; nothing to undo")
        return
    original = {"statusLine": None, NEXT: None}
    if os.path.exists(SAVED):
        with open(SAVED, encoding="utf-8") as f:
            original = json.load(f)
        old_next = OLD_PREFIX + NEXT[len(PREFIX):]
        if old_next in original:
            original.setdefault(NEXT, original.pop(old_next))
    elif settings.get("env", {}).get(NEXT):
        # No saved copy: rebuild the previous status line from the command that was moved aside.
        restored = {k: v for k, v in settings["statusLine"].items() if k != "refreshInterval"}
        original["statusLine"] = dict(restored, command=settings["env"][NEXT])
    if original["statusLine"] is None:
        del settings["statusLine"]
    else:
        settings["statusLine"] = original["statusLine"]
    env = settings.get("env", {})
    if original.get(NEXT) is None:
        env.pop(NEXT, None)
    else:
        env[NEXT] = original[NEXT]
    if "env" in settings and not env:
        del settings["env"]
    save(settings)
    if os.path.exists(SAVED):
        os.remove(SAVED)
    print("statusline: restored the status line as it was before make install")


if __name__ == "__main__":
    {"add": add, "remove": remove, "migrate": lambda: (lambda s: migrate(s) and save(s))(load())}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()

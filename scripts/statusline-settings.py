#!/usr/bin/env python3
"""Adds the recording indicator to Claude Code's status line, or takes it away again.

  statusline-settings.py add     run by make install
  statusline-settings.py remove  run by make uninstall

add points "statusLine" in ~/.claude/settings.json at statusline.sh. A status line command that was already set
moves to env.MEETING_LISTEN_STATUSLINE_NEXT, so it keeps showing after the indicator. The statusLine as it was is saved,
and remove puts it back. settings.json is backed up before every change.
"""
import json
import os
import shutil
import sys
import time

HOME = os.path.expanduser("~")
SETTINGS = os.environ.get("CLAUDE_SETTINGS", os.path.join(HOME, ".claude", "settings.json"))
DATA = os.environ.get("MEETING_LISTEN_DIR", os.path.join(HOME, ".local", "share", "meeting-listen"))
SAVED = os.path.join(DATA, "statusline-original.json")
COMMAND = "~/.claude/skills/meeting-listen/bin/statusline.sh"
NEXT = "MEETING_LISTEN_STATUSLINE_NEXT"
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
    tmp = SETTINGS + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, SETTINGS)


def is_ours(status_line):
    return isinstance(status_line, dict) and status_line.get("command") == COMMAND


def add():
    settings = load()
    current = settings.get("statusLine")
    if is_ours(current):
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
        print("statusline: the status line now shows 🔴 REC while meeting-listen is running")
    else:
        settings.setdefault("env", {})[NEXT] = current["command"]
        updated = dict(current, command=COMMAND)
        updated.setdefault("refreshInterval", REFRESH)
        settings["statusLine"] = updated
        print(f"statusline: the status line now shows 🔴 REC while meeting-listen is running, followed by your own ({current['command']})")
    save(settings)


def remove():
    settings = load()
    if not is_ours(settings.get("statusLine")):
        print("statusline: not set up by meeting-listen; nothing to undo")
        return
    original = {"statusLine": None, NEXT: None}
    if os.path.exists(SAVED):
        with open(SAVED, encoding="utf-8") as f:
            original = json.load(f)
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
    {"add": add, "remove": remove}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()

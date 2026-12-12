#!/usr/bin/env python3
"""Records work done after a meeting in the meeting's own JSON, under "afterMeeting", for the next meeting's preparation.

    after-meeting.py <meeting.json> --kind task|research|decision --about <question or answer> --summary <what was done>
                     [--evidence <repository/path:line, commit, URL> ...]

The file is rewritten whole (to a temporary file, then renamed), under a lock, keeping everything else in it as it was.
"""
import argparse, datetime, fcntl, json, os, sys, tempfile

parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
parser.add_argument("file")
parser.add_argument("--kind", required=True, choices=["task", "research", "decision"])
parser.add_argument("--about", default="", help="the question, answer or task from the meeting this is about")
parser.add_argument("--summary", required=True, help="what was done or found, in a sentence or two")
parser.add_argument("--evidence", action="append", default=[], help="repeat for several")
args = parser.parse_args()

path = os.path.abspath(os.path.expanduser(args.file))
if not os.path.isfile(path):
    sys.exit(f"Error: no such file: {path}")
with open(os.open(path + ".lock", os.O_CREAT | os.O_WRONLY, 0o600), "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    with open(path, encoding="utf-8") as f:
        meeting = json.load(f)
    if not isinstance(meeting, dict) or "entries" not in meeting:
        sys.exit(f"Error: {path} is not a meeting saved by Meetlint")
    entry = {
        "at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "kind": args.kind,
        "about": args.about.strip(),
        "summary": args.summary.strip(),
        "evidence": [e.strip() for e in args.evidence if e.strip()],
    }
    meeting.setdefault("afterMeeting", []).append(entry)
    fd, temporary = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".after-meeting-", suffix=".json")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(meeting, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    os.replace(temporary, path)
# The lock file stays: removing it would let one writer lock the old file and another a new one.
print(f"Recorded in {path} ({len(meeting['afterMeeting'])} after the meeting)")

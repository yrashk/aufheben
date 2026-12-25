"""Daily JSON Lines files following observability.rs at d5c3c738 (LICENSE.hegel)."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
import re
import sys
from threading import Lock


_last_pruned = None
_prune_lock = Lock()


def _prune(directory, day):
    global _last_pruned
    with _prune_lock:
        if _last_pruned == (directory, day):
            return
        _last_pruned = directory, day
    cutoff = (day - timedelta(days=8)).isoformat()
    for entry in directory.iterdir():
        if (re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}_(testcases|info)\.jsonl", entry.name)
                and entry.name[:10] < cutoff):
            try:
                entry.unlink()
            except OSError:
                pass


class ObservationFiles:
    def __init__(self, destination, start):
        # The settings adapter already escapes literal path strings.
        self.destination = ".hegel/observed" if destination == "" else destination
        self.day = datetime.fromtimestamp(start, timezone.utc).date()
        self.cases = None

    def append(self, kind, line):
        if self.destination is None:
            return
        try:
            encoded = (line + "\n").encode("utf-8")
            if self.cases is not None and kind == "testcases":
                self.cases.write(encoded)
                return
            directory = Path(self.destination)
            # The pinned directory helper accepts any existing path. A
            # failed directory scan still consumes this day's prune attempt.
            if self.cases is None and not directory.exists():
                directory.mkdir(parents=True, exist_ok=True)
            _prune(directory, self.day)
            path = directory / f"{self.day}_{kind}.jsonl"
            if kind == "testcases":
                self.cases = path.open("ab", buffering=0)
                self.cases.write(encoded)
            else:
                with path.open("ab") as output:
                    output.write(encoded)
        except (OSError, ValueError):
            self.close()
            print(f"Failed to append an observability record in {self.destination}", file=sys.stderr)
            self.destination = None

    def close(self):
        if self.cases is not None:
            self.cases.close()
            self.cases = None

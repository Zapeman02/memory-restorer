"""Match a generated export using only the ZIPs, then compare with expected.json.

python3 verify.py out/small
"""
import json
import sys
import time
import zipfile
from bisect import bisect_left, bisect_right
from datetime import datetime, timedelta, timezone
from pathlib import Path

WINDOW = 2
OFFSETS = sorted(range(-14, 15), key=abs)


def read_export(folder: Path) -> tuple[list[dict], dict[str, int]]:
    rows, files = [], {}
    for path in folder.glob("*.zip"):
        with zipfile.ZipFile(path) as archive:
            for entry in archive.infolist():
                if entry.filename.endswith("memories_history.json"):
                    rows = json.loads(archive.read(entry))["Saved Media"]
                elif "-main." in entry.filename:
                    stamp = datetime(*entry.date_time, tzinfo=timezone.utc)
                    files[Path(entry.filename).name] = int(stamp.timestamp())
    return rows, files


def parse_row(row: dict) -> tuple[int, str, tuple[float, float] | None, bool]:
    stamp = datetime.strptime(row["Date"], "%Y-%m-%d %H:%M:%S UTC").replace(tzinfo=timezone.utc)
    latitude, longitude = map(float, row["Location"].split(":")[1].split(","))
    location = (latitude, longitude) if (latitude, longitude) != (0, 0) else None
    return int(stamp.timestamp()), row["Date"], location, row["Media Type"] == "Video"


def match(rows: list[dict], files: dict[str, int]) -> tuple[int, dict[str, tuple]]:
    parsed = sorted(map(parse_row, rows), key=lambda row: row[0])
    times = [row[0] for row in parsed]

    def candidates(name: str, stamp: int) -> list:
        nearby = parsed[bisect_left(times, stamp - WINDOW):bisect_right(times, stamp + WINDOW)]
        return [row for row in nearby if row[3] == name.endswith(".mp4")]

    def resolve(name: str, stamp: int) -> tuple[str, str, tuple[float, float] | None]:
        found = candidates(name, stamp)
        if not found:
            return "no-row", name[:10], None
        nearest = min(found, key=lambda row: abs(row[0] - stamp))
        if len({row[2] for row in found}) > 1:
            return "place-unclear", nearest[1], None
        return "matched", nearest[1], nearest[2]

    offset = max(OFFSETS, key=lambda hours: sum(bool(candidates(n, t - hours * 3600)) for n, t in files.items()))
    return offset, {name: resolve(name, stamp - offset * 3600) for name, stamp in files.items()}


def main(folder: Path) -> int:
    expected = json.loads((folder / "expected.json").read_text())
    rows, files = read_export(folder)
    started = time.perf_counter()
    offset, matches = match(rows, files)
    elapsed = time.perf_counter() - started

    errors = [] if files.keys() == expected.keys() else ["media files differ from expected.json"]
    for name, answer in expected.items():
        wanted = (answer["status"], answer["date"], tuple(answer["location"]) if answer["location"] else None)
        if matches.get(name) != wanted:
            errors.append(f"{answer['case']}: {matches.get(name)}, expected {wanted}")

    uncertain = sum(answer["status"] != "matched" for answer in expected.values())
    print(*errors, sep="\n", end="\n" if errors else "")
    print(f"{len(expected) - len(errors)}/{len(expected)} correct ({uncertain} meant to be uncertain), "
          f"clock offset {offset} h, matched in {elapsed * 1000:.0f} ms")
    return bool(errors)


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))

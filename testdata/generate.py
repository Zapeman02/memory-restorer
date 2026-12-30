"""Generate a fake Snapchat export (split ZIPs) plus expected.json with the correct answers.

python3 generate.py out/small
python3 generate.py out/large --bulk 2000
"""
import argparse
import json
import random
import subprocess
import tempfile
import uuid
import zipfile
from dataclasses import dataclass, replace
from datetime import datetime, timedelta
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = (960, 1700)
EXPORT_ID = "1700000000000"
STOCKHOLM = (59.3293, 18.0686)
PARIS = (48.8584, 2.2945)
NEW_YORK = (40.7484, -73.9857)


@dataclass
class Memory:
    name: str
    date: str
    location: tuple[float, float] | None = STOCKHOLM
    video: bool = False
    rotated: bool = False
    overlay: str | None = None
    status: str = "matched"

    @property
    def taken(self) -> datetime:
        return datetime.fromisoformat(self.date)


CASES = [
    Memory("plain photo", "2017-06-03 10:15:21"),
    Memory("webp overlay", "2018-07-14 21:40:08", PARIS, overlay="webp"),
    Memory("png overlay", "2019-12-24 15:00:33", overlay="png"),
    Memory("overlay with other shape", "2020-02-29 08:05:10", overlay="other-shape"),
    Memory("no location", "2020-08-19 12:30:45", None),
    Memory("next day in Stockholm", "2021-12-31 23:30:00"),
    Memory("plain video", "2022-05-01 18:22:07", NEW_YORK, video=True),
    Memory("rotated video + overlay", "2022-05-02 09:11:54", video=True, rotated=True, overlay="webp"),
    Memory("burst A", "2023-09-09 14:00:05"),
    Memory("burst B", "2023-09-09 14:00:05"),
    Memory("uncertain A", "2024-03-16 11:00:01", STOCKHOLM, status="place-unclear"),
    Memory("uncertain B", "2024-03-16 11:00:02", PARIS, status="place-unclear"),
    Memory("burst, other place A", "2024-08-01 19:20:30", STOCKHOLM, status="place-unclear"),
    Memory("burst, other place B", "2024-08-01 19:20:30", NEW_YORK, status="place-unclear"),
    Memory("photo and video at once", "2024-10-10 10:10:10", PARIS),
    Memory("video and photo at once", "2024-10-10 10:10:10", STOCKHOLM, video=True),
    Memory("file without row", "2024-11-11 11:11:11", status="no-row"),
    Memory("transparent overlay", "2025-01-10 07:45:30", overlay="transparent"),
    Memory("broken overlay", "2025-10-26 01:30:12", overlay="broken"),
]
# The same photo saved twice, first without text and a while later with it.
COPIES = [
    Memory("copy A", "2024-05-01 12:00:00"),
    Memory("copy A", "2024-05-01 12:09:00", overlay="webp"),
    Memory("copy B", "2024-06-01 12:00:00"),
    Memory("copy B", "2024-06-01 12:09:00", overlay="webp"),
    Memory("copy C", "2024-07-01 12:00:00"),
    Memory("copy C", "2024-07-01 12:04:00"),
    Memory("copy C", "2024-07-01 12:09:00", overlay="webp"),
]

ROW_WITHOUT_MEDIA = Memory("deleted memory", "2021-04-04 04:04:04")


def encode(image: Image.Image, fmt: str) -> bytes:
    buffer = BytesIO()
    image.save(buffer, fmt)
    return buffer.getvalue()


def draw_photo(memory: Memory, rng: random.Random, size=SIZE) -> Image.Image:
    # Soft random colours, so that every photo is recognisable when looking for duplicates.
    image = Image.new("RGB", (5, 9))
    image.putdata([tuple(rng.randrange(20, 170) for _ in range(3)) for _ in range(45)])
    image = image.resize(size, Image.Resampling.BICUBIC)
    place = "%.4f, %.4f" % memory.location if memory.location else "no location"
    text = f"{memory.name}\n{memory.date} UTC\n{place}"
    ImageDraw.Draw(image).multiline_text((50, 120), text, "white", ImageFont.load_default(56), spacing=20)
    return image


def draw_overlay(kind: str) -> bytes:
    if kind == "broken":
        return b"SCOF" + bytes(200)
    size = (828, 1548) if kind == "other-shape" else SIZE
    image = Image.new("RGBA", size, (0, 0, 0, 0))
    if kind != "transparent":
        draw = ImageDraw.Draw(image)
        middle = size[1] // 2
        draw.rectangle((0, middle - 60, size[0], middle + 60), (0, 0, 0, 150))
        draw.text((size[0] // 2, middle), f"CAPTION ({kind})", "white", ImageFont.load_default(56), anchor="mm")
    return encode(image, "PNG" if kind == "png" else "WEBP")


def encode_video(memory: Memory, frame: Image.Image) -> bytes:
    with tempfile.TemporaryDirectory() as folder:
        still, clip, output = (Path(folder) / name for name in ("frame.png", "clip.mp4", "output.mp4"))
        (frame.rotate(-90, expand=True) if memory.rotated else frame).save(still)
        ffmpeg = ["ffmpeg", "-v", "error", "-y"]
        subprocess.run([*ffmpeg, "-loop", "1", "-i", still, "-f", "lavfi", "-i", "sine=frequency=440",
                        "-t", "3", "-r", "30", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", clip], check=True)
        rotation = ["-display_rotation", "90"] if memory.rotated else []
        subprocess.run([*ffmpeg, *rotation, "-i", clip, "-c", "copy", output], check=True)
        return output.read_bytes()


def bulk_memories(count: int, rng: random.Random) -> list[Memory]:
    start = datetime(2016, 1, 1)
    # Spacing keeps every bulk timestamp unambiguous, so all of them must match.
    step = 9 * 365 * 86400 // count
    if step < 20:
        raise SystemExit("--bulk is too large")
    return [
        Memory(
            f"bulk {i}",
            str(start + timedelta(seconds=i * step + rng.randrange(step - 10))),
            rng.choice([STOCKHOLM, PARIS, NEW_YORK, None]),
            video=i % 10 == 0,
            # Drawing text on hundreds of videos takes many minutes in the simulator.
            overlay="webp" if i % 4 == 0 and i % 10 else None,
        )
        for i in range(count)
    ]


def split_export(folder: Path, seed: int) -> None:
    """Videos cut into ten second clips, in random order: one moving, one still, two that only
    follow each other, and two still ones where the times tell the order."""
    rng = random.Random(seed)
    folder.mkdir(parents=True, exist_ok=True)
    clips, expected = [], {"joined": [], "unclear": []}

    def add(memory: Memory, data: bytes) -> str:
        stem = f"{memory.date[:10]}_{str(uuid.UUID(int=rng.getrandbits(128), version=4)).upper()}"
        clips.append((stem, memory, data))
        return stem

    def cut(source: Memory, crop: str, lengths: tuple[int, ...] = (10, 10, 4), has_times: bool = False) -> list[str]:
        wide = draw_photo(source, rng, (2400, 960))
        with tempfile.TemporaryDirectory() as temporary:
            still = Path(temporary) / "wide.png"
            wide.save(still)
            stems = []
            for part, length in enumerate(lengths):
                output = Path(temporary) / f"{part}.mp4"
                moving = crop.replace("T", f"(t+{part * 10})")
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-r", "30", "-i", still, "-f", "lavfi",
                                "-i", f"sine=frequency={300 + part * 200}", "-t", str(length), "-vf", f"crop=540:960:{moving}:y=0",
                                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", output], check=True)
                memory = source
                if has_times:
                    end = datetime.fromisoformat(source.date) + timedelta(seconds=sum(lengths[:part + 1]))
                    memory = replace(source, date=str(end))
                stems.append(add(memory, output.read_bytes()))
            return stems

    moving = Memory("cut and moving", "2019-05-04 18:30:45", PARIS, video=True, overlay="webp")
    expected["joined"].append(cut(moving, "x='T*70'"))
    clips.append((clips[0][0][:-1] + ("0" if clips[0][0][-1] != "0" else "1"), moving, clips[0][2]))
    expected["unclear"].append(cut(Memory("cut and still", "2019-06-01 12:00:00", video=True), "x='0*T'"))
    # Right after each other in front of the same still view, so only the times and the short clips tell them apart.
    still = cut(Memory("two still videos", "2019-07-01 19:53:53", video=True), "x='0*T'", (10, 10, 7, 10, 10, 5), True)
    expected["joined"] += [still[:3], still[3:]]
    for number, date in enumerate(("2020-01-01 10:00:00", "2020-01-01 10:00:04")):
        memory = Memory(f"own video {number}", date, video=True)
        add(memory, encode_video(memory, draw_photo(memory, rng)))

    with zipfile.ZipFile(folder / f"mydata~{EXPORT_ID}.zip", "w") as archive:
        rows = [json_row(memory) for _, memory, _ in clips]
        archive.writestr("json/memories_history.json", json.dumps({"Saved Media": rows}))
        for stem, memory, data in rng.sample(clips, len(clips)):
            write_media(archive, f"{stem}-main.mp4", data, memory.taken)
            if memory.overlay:
                write_media(archive, f"{stem}-overlay.png", draw_overlay(memory.overlay), memory.taken)
    (folder / "expected.json").write_text(json.dumps(expected, indent=2))
    print(f"{len(clips)} clips in {folder}")


class BulkMedia:
    """Reuses a few heavy files, since only size and count matter for performance."""

    def __init__(self, rng: random.Random):
        template = Memory("bulk", "2016-01-01 00:00:00")
        noise = Image.effect_noise(SIZE, 60).convert("RGB")
        frames = [Image.blend(draw_photo(template, rng), noise, 0.35) for _ in range(8)]
        self.photos = [encode(frame, "JPEG") for frame in frames]
        self.video = encode_video(template, frames[0])
        self.overlay = draw_overlay("webp")

    def main(self, memory: Memory, rng: random.Random) -> bytes:
        return self.video if memory.video else rng.choice(self.photos)


def json_row(memory: Memory) -> dict:
    latitude, longitude = memory.location or (0.0, 0.0)
    return {
        "Date": f"{memory.date} UTC",
        "Media Type": "Video" if memory.video else "Image",
        "Location": f"Latitude, Longitude: {latitude}, {longitude}",
        "Download Link": "",
        "Media Download Url": "",
    }


def expected_row(memory: Memory) -> dict:
    return {
        "case": memory.name,
        "status": memory.status,
        "date": memory.date[:10] if memory.status == "no-row" else f"{memory.date} UTC",
        "location": memory.location if memory.status == "matched" else None,
        "video": memory.video,
        "overlay": memory.overlay,
    }


def write_media(archive: zipfile.ZipFile, name: str, data: bytes, stamp: datetime) -> None:
    archive.writestr(zipfile.ZipInfo(f"memories/{name}", stamp.timetuple()[:6]), data)


def generate(folder: Path, bulk: int, parts: int, clock_offset: int, seed: int, cases: list[Memory]) -> None:
    rng = random.Random(seed)
    folder.mkdir(parents=True, exist_ok=True)
    memories = cases + bulk_memories(bulk, rng) if bulk else list(cases)
    bulk_media = BulkMedia(rng) if bulk else None

    rows = [json_row(memory) for memory in [*memories, ROW_WITHOUT_MEDIA] if memory.status != "no-row"]
    rows.sort(key=lambda row: row["Date"], reverse=True)
    shuffled = rng.sample(memories, len(memories))
    expected = {}

    for part in range(parts):
        suffix = f"-{part + 1}" if part else ""
        with zipfile.ZipFile(folder / f"mydata~{EXPORT_ID}{suffix}.zip", "w") as archive:
            if part == 0:
                archive.writestr("json/memories_history.json", json.dumps({"Saved Media": rows}, indent=2))
                archive.writestr("index.html", "<html></html>")
            archive.writestr("html/memories.html", f"<html>part {part + 1}</html>")
            for memory in shuffled[part::parts]:
                is_bulk = memory.name.startswith("bulk ")
                stem = f"{memory.date[:10]}_{str(uuid.UUID(int=rng.getrandbits(128), version=4)).upper()}"
                stamp = memory.taken + timedelta(hours=clock_offset)
                main_name = f"{stem}-main.{'mp4' if memory.video else 'jpg'}"
                if is_bulk:
                    data = bulk_media.main(memory, rng)
                else:
                    is_copy = memory in COPIES
                    photo = draw_photo(Memory(memory.name, "") if is_copy else memory, random.Random(memory.name) if is_copy else rng)
                    data = encode_video(memory, photo) if memory.video else encode(photo, "JPEG")
                write_media(archive, main_name, data, stamp)
                if memory.overlay:
                    overlay = bulk_media.overlay if is_bulk else draw_overlay(memory.overlay)
                    write_media(archive, f"{stem}-overlay.png", overlay, stamp)
                expected[main_name] = expected_row(memory)

    (folder / "expected.json").write_text(json.dumps(expected, indent=2))
    size = sum(path.stat().st_size for path in folder.glob("*.zip"))
    print(f"{len(memories)} memories, {parts} ZIPs, {size / 1e6:.0f} MB in {folder}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--bulk", type=int, default=0, help="extra memories for performance tests")
    parser.add_argument("--parts", type=int, default=2)
    parser.add_argument("--clock-offset", type=int, default=0, help="whole hours the ZIP clock is off from UTC")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--split", action="store_true", help="make an export of videos cut into clips instead")
    parser.add_argument("--copies", action="store_true", help="make an export of photos saved with and without text instead")
    parser.add_argument("--zip64", action="store_true", help="write the records that archives over 4 GB have")
    args = parser.parse_args()
    if args.zip64:
        zipfile.ZIP64_LIMIT = 1000
    if args.split:
        split_export(args.folder, args.seed)
        raise SystemExit
    generate(args.folder, args.bulk, args.parts, args.clock_offset, args.seed, COPIES if args.copies else CASES)

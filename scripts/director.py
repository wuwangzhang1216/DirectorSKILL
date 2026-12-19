"""Compile a Director shot plan to an Animate Shots timeline. No scene imports."""

import json
import math
import tempfile
from decimal import ROUND_HALF_UP, Decimal
from hashlib import sha256
from pathlib import Path


def check(ok, message):
    if not ok:
        raise ValueError(message)


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def text_fields(obj, fields, where):
    for key in fields:
        check(isinstance(obj.get(key), str) and obj[key].strip(), f"{where}: missing {key}")


def read(path):
    def invalid(token):
        raise ValueError(f"Invalid number {token}")

    return json.loads(path.read_text(encoding="utf-8"), parse_constant=invalid)


def compile_plan(plan):
    text_fields(plan, ["title", "script"], "director.json")
    fps = plan["fps"]
    check(type(fps) is int and 1 <= fps <= 120, "fps must be an integer from 1 to 120")
    check(isinstance(plan["shots"], list) and plan["shots"], "Add shots to director.json")
    if plan.get("sequence"):
        check(len(plan["shots"]) >= 2, "A sequence needs at least two connected shots")
        prior = None
        for row in plan["shots"]:
            text_fields(row, ["entry", "exit"], row["id"])
            check(
                prior is None or row["entry"] == prior, f"{row['id']}: entry must match the preceding exit"
            )
            prior = row["exit"]
    film = dict(size=plan["size"], fps=fps, seed=plan.get("seed", 0), shots=[], audio=[])
    start, exact = 0, Decimal(0)
    for row in plan["shots"]:
        sid = row["id"]
        text_fields(row, ["id", "scene", "beat", "blocking", "move", "anchors"], sid)
        check(("frames" in row) != ("seconds" in row), f"{sid}: use frames or seconds")
        if "frames" in row:
            frames = row["frames"]
            check(type(frames) is int and frames > 0, f"{sid}: bad frames")
            exact += frames
        else:
            seconds = row["seconds"]
            check(number(seconds) and seconds > 0, f"{sid}: bad seconds")
            exact += Decimal(str(seconds)) * fps
        # Round cumulative cuts, so fractional shot lengths cannot accumulate drift.
        end = int(exact.to_integral_value(rounding=ROUND_HALF_UP))
        check(end > start, f"{sid}: less than one frame at this cut")
        shot = {k: row[k] for k in ("id", "scene", "params", "tracks", "deps", "offset") if k in row}
        if shot.get("offset") == "timeline":
            shot["offset"] = start / fps
        shot["frames"] = end - start
        film["shots"].append(shot)
        for source in row.get("audio", []):
            cue = dict(source)
            check(("frame" in cue) != ("at" in cue), f"{sid}: use local frame or at for audio")
            if "frame" in cue:
                i = cue.pop("frame")
                check(type(i) is int and 0 <= i < end - start, f"{sid}: cue outside shot")
                cue["at"] = (start + i) / fps
            else:
                t = cue["at"]
                check(number(t) and 0 <= t < (end - start) / fps, f"{sid}: cue outside shot")
                cue["at"] = start / fps + t
            film["audio"].append(cue)
        start = end
    if "target_seconds" in plan:
        target = plan["target_seconds"]
        check(number(target) and abs(start - target * fps) < 0.500001, "Cut misses target_seconds")
    check("audio" not in plan, "Place each sound in its shot's audio array")
    return film


def write(path, content):
    if path.is_file() and path.read_text(encoding="utf-8") == content:
        return
    with tempfile.NamedTemporaryFile("w", dir=path.parent, encoding="utf-8", delete=False) as tmp:
        tmp.write(content)
    Path(tmp.name).replace(path)


def digest(data):
    return sha256(json.dumps(data, sort_keys=True, allow_nan=False).encode()).hexdigest()


def publish(root, plan, film):
    """Leave hand-edited timelines alone. Call only after validating all dependencies."""
    path = root / "film.json"
    if path.exists():
        previous = read(path)
        signature = previous.pop("_generated_from_director", None)
        check(
            signature == digest(previous),
            "film.json has independent edits. Preserve them and move it aside before rebuilding.",
        )
    data = dict(film, _generated_from_director=digest(film))
    write(path, json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n")
    lines = [
        "# " + plan["title"],
        "",
        plan["script"],
        "",
        "| # | Sec | Beat | Blocking | Move | Anchors |",
        "|---|---|---|---|---|---|",
    ]
    start = 0
    for row, shot in zip(plan["shots"], film["shots"]):
        end = start + shot["frames"]
        span = f"{start / film['fps']:.3f}–{end / film['fps']:.3f}"
        cells = [row["id"], span, row["beat"], row["blocking"], row["move"], row["anchors"]]
        lines.append("| " + " | ".join(s.replace("|", r"\|").replace("\n", " ") for s in cells) + " |")
        start = end
    (root / "out").mkdir(exist_ok=True)
    write(root / "out/director.md", "\n".join(lines) + "\n")

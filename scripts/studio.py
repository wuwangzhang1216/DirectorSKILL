"""Offline shot renderer. Run with --help. Project scene modules are executable Python."""

import argparse
from collections import deque
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
from importlib import import_module
import json
import math
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tempfile
import time

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
FF = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", "-y"]


def init(dest, example):
    dst = Path(dest).resolve()
    src = HERE.parent / "assets"
    require(
        (HERE.parent / "requirements.txt").is_file() and src.is_dir(),
        "Use the installed skill scripts/studio.py to initialize a new project",
    )
    dst.mkdir(parents=True, exist_ok=False)
    for name in ("studio.py", "motion.py", "score.py", "director.py", "LICENSE.animate-shots"):
        shutil.copyfile(HERE / name, dst / name)
    shutil.copyfile(HERE.parent / "requirements.txt", dst / "requirements.txt")
    if example:
        shutil.copyfile(src / f"{example}.py", dst / f"{example}.py")
        timeline = "director" if example == "koi" else "film"
        shutil.copyfile(src / f"{example}.json", dst / f"{timeline}.json")
    else:
        timeline = "director"
        blank = dict(title="", script="", size=[1280, 720], fps=24, shots=[])
        (dst / "director.json").write_text(json.dumps(blank, indent=2) + "\n")
    print(f"Created {dst}. Edit {timeline}.json and scene modules, then run python3 studio.py board.")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def local(rel):
    p = (HERE / rel).resolve()
    require(HERE in p.parents and p.is_file(), f"Missing or nonlocal input {rel}")
    return p


def dependencies(s):
    files = [s["scene"] + ".py", *s.get("deps", [])]
    for layer in s.get("params", {}).get("layers", []):
        files.append(layer["src"])
        require(layer["track"] in s.get("tracks", {}), f"Missing track {layer['track']}")
    return sorted(set(files))


def load():
    from motion import EASE
    from score import KINDS
    import director

    source = HERE / "director.json"
    if source.is_file():
        plan = director.read(source)
        data = director.compile_plan(plan)
    else:
        data = director.read(HERE / "film.json")
        require("_generated_from_director" not in data, "Restore director.json before rendering")
    w, h = data["size"]
    fps = data["fps"]
    require(
        all(type(n) == int and n >= 16 and n % 2 == 0 for n in [w, h]), "Use even width and height >= 16"
    )
    require(type(fps) == int and 1 <= fps <= 120, "Use integer fps 1..120")
    require(type(data.get("seed", 0)) == int and data.get("seed", 0) >= 0, "Use a nonnegative integer seed")
    require(data["shots"], "Empty timeline")
    names = set()
    total = 0
    for s in data["shots"]:
        name = s["id"]
        require(re.fullmatch("[a-zA-Z0-9_-]+", name) and name not in names, f"Bad or duplicate id {name}")
        names.add(name)
        require(re.fullmatch("[a-zA-Z][a-zA-Z0-9_]*", s["scene"]), f"Invalid module in {name}")
        require(type(s["frames"]) == int and s["frames"] > 0, f"Bad frame count in {name}")
        require(director.number(s.get("offset", 0)), f"Bad offset in {name}")
        for path in dependencies(s):
            local(path)
        for key, keys in s.get("tracks", {}).items():
            require(keys, f"Empty track {name}/{key}")
            prev = -1
            dim = None
            for row in keys:
                require(
                    len(row) in [2, 3] and (len(row) == 2 or row[2] in EASE), f"Invalid ease {name}/{key}"
                )
                require(
                    0 <= row[0] <= s["frames"] / fps + 1e-6 and row[0] > prev,
                    f"Unordered/out-of-bounds {name}/{key}",
                )
                prev = row[0]
                vals = row[1] if isinstance(row[1], list) else [row[1]]
                require(
                    vals and all(math.isfinite(x) for x in vals) and dim in (None, len(vals)),
                    f"Bad values {name}/{key}",
                )
                dim = len(vals)
                if key == "camera":
                    require(dim == 4 and vals[2] > 0, f"Camera needs [x,y,positive zoom,roll] in {name}")
        total += s["frames"]
    for cue in data.get("audio", []):
        require(
            cue["kind"] in KINDS
            and 0 <= cue["at"] < total / fps
            and cue.get("dur", 1) > 0
            and -1 <= cue.get("pan", 0) <= 1,
            f"Bad cue {cue}",
        )
        if cue["kind"] == "file":
            local(cue["src"])
    if source.is_file():
        director.publish(HERE, plan, data)
    return data, total


def sound_key(cues):
    if not cues:
        return None
    sha = sha256(local("score.py").read_bytes())
    for cue in cues:
        if cue["kind"] == "file":
            with local(cue["src"]).open("rb") as fd:
                for chunk in iter(lambda: fd.read(1 << 20), b""):
                    sha.update(chunk)
    return sha.hexdigest()


def fingerprint(frame, draft):
    import PIL, numpy

    sha = sha256()
    meta = [
        frame.w,
        frame.h,
        frame.n,
        frame.fps,
        frame.shot,
        frame.seed,
        draft,
        PIL.__version__,
        numpy.__version__,
        sys.version_info[:2],
    ]
    sha.update(json.dumps(meta, sort_keys=True).encode())
    for f in ["studio.py", "motion.py", *dependencies(frame.shot)]:
        with local(f).open("rb") as fd:
            for chunk in iter(lambda: fd.read(1 << 20), b""):
                sha.update(chunk)
    return sha.hexdigest()[:20]


def paint(f):
    from PIL import Image

    module = import_module(f.shot["scene"])
    require(
        Path(module.__file__).resolve() == local(f.shot["scene"] + ".py"),
        "Rename scene to avoid import collision",
    )
    img = module.render(f)
    require(
        isinstance(img, Image.Image) and img.size == (f.w, f.h) and img.mode == "RGB",
        f"{f.shot['id']} frame {f.i} must return RGB {f.w}x{f.h}",
    )
    return img


def rgb(f):
    return paint(f).tobytes()


def stream(f, jobs):
    from dataclasses import replace

    if jobs == 1:
        for i in range(f.n):
            yield rgb(replace(f, i=i))
        return
    with ProcessPoolExecutor(jobs) as pool:
        pending = deque()
        for i in range(f.n):
            pending.append(pool.submit(rgb, replace(f, i=i)))
            if len(pending) >= jobs * 2:
                yield pending.popleft().result()
        while pending:
            yield pending.popleft().result()


def encode(f, dest, draft, jobs, progress=None):
    # The 4K pipeline streams a full-size RGB frame. Give x264 more parallelism
    # on those projects while preserving the legacy codec settings and caches.
    cinema = f.shot["scene"] == "danru_camera" and not draft
    cmd = FF + [
        "-f",
        "rawvideo",
        "-pix_fmt",
        "rgb24",
        "-s",
        f"{f.w}x{f.h}",
        "-framerate",
        str(f.fps),
        "-i",
        "pipe:0",
        "-an",
        "-c:v",
        "libx264",
        "-threads",
        "8" if cinema else "2",
        "-pix_fmt",
        "yuv420p",
        "-vf",
        "scale=out_color_matrix=bt709",
        "-colorspace",
        "bt709",
        "-color_primaries",
        "bt709",
        "-color_trc",
        "bt709",
        "-crf",
        "21" if draft else "16",
        "-preset",
        "veryfast" if draft or cinema else "fast",
        "-video_track_timescale",
        str(1000 * f.fps),
        "-bf",
        "0",
        str(dest),
    ]
    with sp.Popen(cmd, stdin=sp.PIPE) as proc:
        for i, raw in enumerate(stream(f, jobs), 1):
            proc.stdin.write(raw)
            if progress and i % 12 == 0:
                progress(i)
    require(proc.returncode == 0, f"Encoding failed at {f.shot['id']}")


def info(path):
    return json.loads(
        sp.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", str(path)])
    )["streams"]


def matches(v, w, h, frames, fps):
    return (
        v["codec_name"] == "h264"
        and v["width"] == w
        and v["height"] == h
        and int(v.get("nb_frames", 0)) == frames
        and abs(float(v["duration"]) - frames / fps) < 0.5 / fps
    )


def contact(items, path):
    from PIL import Image, ImageDraw

    tw, th = items[0][0].size
    cols = min(4, len(items))
    canvas = Image.new(
        "RGB", (cols * (tw + 8) + 8, math.ceil(len(items) / cols) * (th + 28) + 8), "#101621"
    )
    d = ImageDraw.Draw(canvas)
    for j, (im, label) in enumerate(items):
        x, y = 8 + j % cols * (tw + 8), 8 + j // cols * (th + 28)
        canvas.paste(im, (x, y))
        d.text((x + 1, y + th + 4), label, fill="#eff5ff")
    canvas.save(path)
    print(path.name, flush=True)


def verify(path, frames, audio):
    import numpy as np
    from PIL import Image

    f = frames[0]
    n = sum(x.n for x in frames)
    streams = info(path)
    video = next(v for v in streams if v["codec_type"] == "video")
    sound = [a for a in streams if a["codec_type"] == "audio"]
    require(
        matches(video, f.w, f.h, n, f.fps) and video["pix_fmt"] == "yuv420p",
        "Bad video format, frame count or duration",
    )
    require(bool(sound) == bool(audio), "Audio presence mismatch")
    if sound:
        sp.run(FF + ["-xerror", "-i", str(path), "-map", "0:a", "-f", "null", "-"], check=True)
        require(abs(float(sound[0]["duration"]) - n / f.fps) < 0.05, "A/V duration mismatch")
    w, h = fit(f.w, f.h, 384)
    marks = {}
    k = 0
    for item in frames:
        for i in (0, item.n // 3, 2 * item.n // 3, item.n - 1):
            marks[k + i] = f"{item.shot['id']}   #{k + i}    {(k + i) / f.fps:.2f}s"
        k += item.n
    items = []
    prev = None
    still = longest = dark = 0
    with sp.Popen(
        FF
        + [
            "-xerror",
            "-i",
            str(path),
            "-an",
            "-vf",
            f"scale={w}:{h}",
            "-fps_mode",
            "passthrough",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgb24",
            "pipe:1",
        ],
        stdout=sp.PIPE,
    ) as p:
        for i in range(n):
            buf = p.stdout.read(w * h * 3)
            require(len(buf) == w * h * 3, f"Failed decode at frame {i}")
            if i in marks:
                items.append((Image.frombytes("RGB", (w, h), buf), marks[i]))
            sample = np.frombuffer(buf, dtype=np.uint8).reshape(h, w, 3)[::3, ::3].astype("int16")
            dark += int(sample.mean() < 3)
            still = still + 1 if prev is not None and np.abs(sample - prev).mean() < 0.12 else 0
            longest = max(still, longest)
            prev = sample
        require(not p.stdout.read(1), "Extra video frames")
    require(p.returncode == 0, "Video decode failed")
    contact(items, path.with_suffix(".jpg"))
    result = dict(
        size=[f.w, f.h],
        fps=f.fps,
        frames=n,
        seconds=n / f.fps,
        audio=bool(sound),
        near_black_frames=dark,
        longest_low_motion_seconds=round(longest / f.fps, 3),
    )
    print(json.dumps(result), flush=True)
    return result


def fit(w, h, side):
    ratio = min(1, side / max(w, h))
    return tuple(max(2, 2 * round(d * ratio / 2)) for d in (w, h))


def run(args):
    from motion import Frame
    from dataclasses import replace

    film, total = load()
    w, h = film["size"]
    fps = film["fps"]
    draft = args.mode == "preview" or (args.mode == "verify" and args.draft)
    if draft or args.mode == "board":
        w, h = fit(w, h, 768)
    frames = [Frame(w, h, 0, s["frames"], fps, s, HERE, film.get("seed", 0)) for s in film["shots"]]
    cues = film.get("audio", [])
    out = HERE / "out"
    out.mkdir(exist_ok=True)
    if args.mode == "plan":
        start = 0
        for f in frames:
            print(
                f"{f.shot['id']:20} [{start},{start + f.n}) {start / fps:.3f}s .. {(start + f.n) / fps:.3f}s"
            )
            start += f.n
        print(f"{w}x{h} @ {fps} fps, {total} frames, {len(cues)} cues")
        return
    if args.mode == "board":
        items = []
        for f in frames:
            name = f.shot["id"]
            if args.shot and args.shot != name:
                continue
            ids = args.at if args.at else [0, f.n // 3, 2 * f.n // 3, f.n - 1]
            for i in ids:
                require(0 <= i < f.n, "Board index outside shot")
                img = paint(replace(f, i=i))
                img.thumbnail((420, 420))
                items.append((img, f"{name}   #{i}   {i / fps:.2f}s"))
        require(items, "Unknown shot")
        contact(items, out / "board.jpg")
        return
    name = "preview" if draft else "final"
    target = out / (name + ".mp4")
    if args.mode == "verify":
        saved = json.loads(target.with_suffix(".json").read_text())
        require(
            saved.get("sound_key") == sound_key(cues)
            and saved["film_hash"] == sha256((HERE / "film.json").read_bytes()).hexdigest()
            and [r["key"] for r in saved["shots"]] == [fingerprint(f, draft) for f in frames],
            "Project changed after render. Rebuild before verifying.",
        )
        verify(target, frames, cues)
        return
    rendered = 0

    def progress(i):
        if args.progress:
            import director
            director.write(args.progress, json.dumps({"frames": rendered + i, "total": total}))

    cache = HERE / ".shots"
    cache.mkdir(exist_ok=True)
    log = []
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        tmp = Path(tmp)
        lines = []
        for f in frames:
            start = time.monotonic()
            key = fingerprint(f, draft)
            clip = cache / (key + ".mp4")
            hit = False
            if clip.exists() and not args.force:
                try:
                    hit = matches(info(clip)[0], w, h, f.n, fps)
                except (sp.CalledProcessError, ValueError, KeyError, IndexError):
                    pass
            print(("reuse " if hit else "render ") + f.shot["id"], flush=True)
            if not hit:
                part = tmp / clip.name
                encode(f, part, draft, args.jobs, progress if args.progress else None)
                require(matches(info(part)[0], w, h, f.n, fps), "Invalid shot file")
                part.replace(clip)
            rendered += f.n
            progress(0)
            lines.append(f"file '../{clip.name}'\nduration {f.n / fps:.9f}\n")
            log.append(
                dict(id=f.shot["id"], key=key, reused=hit, elapsed=round(time.monotonic() - start, 2))
            )
        playlist = tmp / "list.txt"
        playlist.write_text("".join(lines))
        cmd = FF + ["-f", "concat", "-safe", "0", "-i", str(playlist)]
        if cues:
            from score import mixdown

            mixdown(cues, total / fps, HERE, tmp / "mix.wav", film.get("seed", 0))
            cmd += ["-i", str(tmp / "mix.wav"), "-map", "0:v", "-map", "1:a", "-c:a", "aac", "-b:a", "320k" if frames[0].shot["scene"] == "danru_camera" else "192k"]
        part = tmp / target.name
        sp.run(cmd + ["-c:v", "copy", "-movflags", "+faststart", str(part)], check=True)
        result = verify(part, frames, cues)
        result["sound_key"] = sound_key(cues)
        result["shots"] = log
        result["film_hash"] = sha256((HERE / "film.json").read_bytes()).hexdigest()
        part.replace(target)
        part.with_suffix(".jpg").replace(target.with_suffix(".jpg"))
        target.with_suffix(".json").write_text(json.dumps(result, indent=2))
        print(target)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest="mode", required=True)
    initp = sub.add_parser("init")
    initp.add_argument("dest")
    initp.add_argument("--example", choices=["stage", "koi"])
    sub.add_parser("plan")
    b = sub.add_parser("board")
    b.add_argument("--shot")
    b.add_argument("--at", type=int, nargs="+", help="Local frame indices")
    for mode in ["preview", "final"]:
        p = sub.add_parser(mode)
        p.add_argument("--jobs", type=int, choices=range(1, 17), default=1)
        p.add_argument("--force", action="store_true")
        p.add_argument("--progress", type=Path, help=argparse.SUPPRESS)
    sub.add_parser("verify").add_argument("--draft", action="store_true")
    a = ap.parse_args()
    try:
        if a.mode == "init":
            init(a.dest, a.example)
        else:
            run(a)
    except (ValueError, KeyError, TypeError, OSError) as error:
        ap.error(str(error))

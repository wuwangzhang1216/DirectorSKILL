"""Turn declarative cut data into an editable film in a clean, trusted staging area."""

import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

from production import CINEMA_SIZES, load_json, local_file

SCRIPTS = Path(__file__).resolve().parent
ASSETS = SCRIPTS.parent / "skills/danru-cinema/assets"
RIGS = {"iris": ("eye", 3.5), "habitats": ("world", 5.0)}


class ArtError(ValueError):
    """A source error that the author can correct before a costly full render."""


def require(ok, detail):
    if not ok:
        raise ArtError(detail)


def identifier(row):
    sid = row["id"]
    require(
        isinstance(sid, str) and re.fullmatch(r"[a-zA-Z0-9_]{1,28}", sid),
        "Invalid shot id",
    )
    return sid


def source(folder, name):
    file = local_file(folder, name)
    require(file and 0 < file.stat().st_size < 200_000, f"Missing or oversized {name}")
    src = file.read_text(encoding="utf-8")
    code = re.sub(r"//[^\n]*|/\*.*?\*/", " ", src, flags=re.S)
    require(
        "#" not in src
        and "\\" not in src
        and not re.search(
            r"\[\[|\b(?:kernel|device|threadgroup|namespace|while|reinterpret_cast|asm|atomic_\w+|texture\w*)\b",
            code,
        ),
        f"{name}: only standalone Metal functions and bounded loops are allowed",
    )
    return src


def write(path, data):
    path.write_text(
        json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n",
        encoding="utf-8",
    )


def copy_sources(project, folder):
    cut = load_json(project, "cut.json")
    for row in cut["shots"]:
        if not row.get("rig"):
            sid = identifier(row)
            (folder / f"{sid}.metal").write_text(
                source(project, f"shot_{sid}.metal"), encoding="utf-8"
            )
    write(folder / "cut.json", cut)


def check_text(value, limit=1000):
    require(
        isinstance(value, str) and value.strip() and len(value) <= limit,
        f"Expected non-empty text under {limit} characters",
    )
    return value


def shot_params(folder, stage, row):
    sid = identifier(row)
    rig = row.get("rig")
    require(rig in (None, "title", *RIGS), f"{sid}: unsupported rig")
    params, deps = {}, []
    if rig == "title":
        params.update(rig=rig, text=check_text(row["text"], 120))
        if row.get("subtitle"):
            params["subtitle"] = check_text(row["subtitle"], 200)
    else:
        look = row.get("look", "macro" if rig == "iris" else "wide")
        require(look in ("macro", "wide"), f"{sid}: invalid look")
        if rig:
            name, seconds = RIGS[rig]
            src = (ASSETS / (name + ".metal")).read_text()
            src += f"\nfloat3 shot(float2 uv,float t,float u){{ return {name}(uv,u*{seconds}); }}\n"
        else:
            src = source(folder, sid + ".metal")
        file = f"shot_{sid}.metal"
        (stage / file).write_text(src, encoding="utf-8")
        params.update(
            file=file, look=look, samples=20 if rig == "iris" else 12 if rig else 8
        )
        deps = ["finish.metal", "lens.swift", file]
    captions = row.get("captions", [])
    require(
        isinstance(captions, list) and len(captions) <= 100, f"{sid}: invalid captions"
    )
    for line in captions:
        a, b = line["start"], line["end"]
        require(
            type(a) in (int, float)
            and type(b) in (int, float)
            and 0 <= a < b <= row["frames"] / 24 + 0.001,
            f"{sid}: caption outside shot",
        )
        check_text(line["text"], 200)
    if captions:
        params["captions"] = captions
    return params, deps


def make_plan(folder, stage, cut, item):
    rows = cut["shots"]
    require(isinstance(rows, list) and 1 <= len(rows) <= 60, "Need 1 to 60 shots")
    require(
        len({identifier(s).lower() for s in rows}) == len(rows), "Duplicate shot id"
    )
    require(
        all(type(r["frames"]) is int and r["frames"] > 0 for r in rows),
        "Invalid frames",
    )
    count = sum(r["frames"] for r in rows)
    require(
        count == item["seconds"] * 24,
        f"Total {count} frames, expected {item['seconds'] * 24}",
    )
    shots = []
    for i, row in enumerate(rows):
        params, deps = shot_params(folder, stage, row)
        shots.append(
            dict(
                id=row["id"],
                frames=row["frames"],
                beat=check_text(row["beat"]),
                blocking=check_text(row["action"]),
                move=check_text(row["camera"]),
                entry=f"Cut {i}",
                exit=f"Cut {i + 1}",
                anchors=row["beat"],
                scene="danru_camera",
                params=params,
                deps=deps,
            )
        )
    require(
        any("file" in s["params"] for s in shots), "A title card alone is not a film"
    )
    shots[0]["audio"] = [
        dict(kind="file", src="mix.wav", at=0, dur=item["seconds"], gain=1)
    ]
    return dict(
        title=check_text(cut["title"], 200),
        script=item["optimizedPrompt"],
        size=CINEMA_SIZES[item["aspect"]],
        fps=24,
        single_take=len(rows) == 1,
        sequence=len(rows) > 1,
        target_seconds=item["seconds"],
        shots=shots,
    )


def install(stage):
    for name in (
        "studio.py",
        "score.py",
        "director.py",
        "motion.py",
        "LICENSE.animate-shots",
    ):
        shutil.copy2(SCRIPTS / name, stage / name)
    for name in ("danru_camera.py", "finish.metal", "lens.swift"):
        shutil.copy2(ASSETS / name, stage / name)
    if (ASSETS / "DanruLens").is_file():
        shutil.copy2(ASSETS / "DanruLens", stage / "DanruLens")
    else:
        subprocess.run(
            ["xcrun", "swiftc", "-O", "lens.swift", "-o", "DanruLens"],
            cwd=stage,
            check=True,
        )


def preflight(stage, plan):
    import numpy as np

    w, h = (int(s / 10) for s in plan["size"])
    errors, stills = [], []
    for shot in plan["shots"]:
        p = shot["params"]
        if "file" not in p:
            continue
        n = shot["frames"]
        times = "".join(f"{u * (n - 1) / 24} 2\n" for u in (0.15, 0.5, 0.85))
        command = ["./DanruLens", str(w), str(h), p["file"], p["look"], str(n)]
        try:
            test = subprocess.run(
                command,
                cwd=stage,
                input=times.encode(),
                capture_output=True,
                timeout=45,
            )
        except subprocess.TimeoutExpired:
            errors.append(f"{p['file']}: reduce shader complexity")
            continue
        if test.returncode or len(test.stdout) != w * h * 4 * 3:
            errors.append(p["file"] + ": " + test.stderr.decode(errors="replace")[:950])
            continue
        frames = (
            np.frombuffer(test.stdout, dtype=np.uint8)
            .reshape(3, h, w, 4)[..., :3]
            .astype(float)
        )
        stills.append((shot["id"], frames.astype(np.uint8)))
        tiles = frames.reshape(3, h // 4, 4, w // 4, 4, 3).mean(axis=(2, 4))
        if np.ptp(tiles) < 6 or (n > 12 and np.abs(np.diff(tiles, axis=0)).max() < 2):
            errors.append(
                p["file"]
                + ": empty or static test frames. Check the camera, light and motion."
            )
    require(not errors, "\n".join(errors))
    return stills


class VisualReview(ArtError):
    """Redirect the next authoring turn to the host's actual rendered proofs."""


def review(folder, stills, target=None):
    from PIL import Image, ImageDraw

    shots = [(sid, f) for sid, f in stills if not target or sid == target]
    frames = [
        (sid, frame)
        for sid, seq in shots
        for frame in (seq if len(shots) <= 6 else seq[1:2])
    ]
    if not frames:
        return
    h, w, _ = frames[0][1].shape
    columns = min(len(frames), 4 if w >= h else 6)
    proof = Image.new(
        "RGB",
        (columns * w, ((len(frames) + columns - 1) // columns) * (h + 18)),
        (19, 20, 21),
    )
    caption = ImageDraw.Draw(proof)
    for i, (sid, frame) in enumerate(frames):
        x, y = i % columns * w, i // columns * (h + 18)
        proof.paste(Image.fromarray(frame), (x, y))
        caption.text((x + 3, y + h + 2), sid, fill="white")
    with tempfile.NamedTemporaryFile(dir=folder, delete=False) as image:
        proof.save(image, "JPEG", quality=93)
    Path(image.name).replace(folder / "proof.jpg")
    scope = (
        f"Only edit {target}.metal. "
        if target
        else "Preserve timing, shot IDs, soundtrack and narrative. "
    )
    raise VisualReview(
        "Visual review required. Inspect proof.jpg via view_image now. "
        + scope
        + "Refine actual weak frames in the Metal sources. Prioritize replacing toy geometry, doll faces, "
        "flat graphic shapes and harsh speculars with convincing optics, material response, detailed "
        "anatomy or motivated partial views, dramatic negative fill, deep shadows and real motion. "
        "Focus on the most distracting problems. Keep successful shots intact. If already excellent, leave unchanged."
    )


def validate_target(folder, project, cut, target):
    """Reject scope drift before paying to render a revision."""
    original = load_json(project, "cut.json")
    old = original.pop("shots")
    new = cut["shots"]
    header = {k: v for k, v in cut.items() if k != "shots"}
    require(
        header == original and [r["id"] for r in new] == [r["id"] for r in old],
        f"Only change {target}, keeping the original title, sound and shot order",
    )
    for before, after in zip(old, new, strict=True):
        sid = before["id"]
        if sid == target:
            require(before["frames"] == after["frames"], f"Keep {sid} frame count")
            continue
        require(before == after, f"Restore unchanged row {sid}")
        if not before.get("rig"):
            require(
                source(project, f"shot_{sid}.metal") == source(folder, f"{sid}.metal"),
                f"Restore unchanged {sid}.metal",
            )


def prepare(folder, project, item, *, needs_review=False):
    sys.path.insert(0, str(ASSETS))
    try:
        import soundtrack
    finally:
        sys.path.pop(0)
    temp = tempfile.TemporaryDirectory(prefix="danru-stage-")
    stage = Path(temp.name).resolve()
    try:
        folder = folder.resolve()
        try:
            cut = load_json(folder, "cut.json")
            plan = make_plan(folder, stage, cut, item)
            if item.get("target"):
                validate_target(folder, project, cut, item["target"])
            score = dict(seconds=item["seconds"], soundtrack=cut["soundtrack"])
            soundtrack.validate(score)
            require(score["soundtrack"].get("cues"), "Supply synchronized sound cues")
            write(stage / "cut.json", cut)
            write(stage / "director.json", plan)
        except (ValueError, KeyError, TypeError, AttributeError, OverflowError) as exc:
            raise ArtError(f"Check cut.json and sources: {exc}") from exc
        install(stage)
        stills = preflight(stage, plan)
        if needs_review:
            review(folder, stills, item.get("target"))
        return temp, stage, soundtrack, score
    except BaseException:
        temp.cleanup()
        raise


def studio(stage, mode, *args):
    launch = "import runpy,sys;sys.path.insert(0,'.');runpy.run_path('studio.py',run_name='__main__')"
    subprocess.run(
        [sys.executable, "-I", "-B", "-u", "-c", launch, mode, *args],
        cwd=stage,
        check=True,
    )


def publish(stage, project):
    for file in stage.rglob("*"):
        if not file.is_file():
            continue
        target = project / file.relative_to(stage)
        target.parent.mkdir(exist_ok=True, parents=True)
        if target.parent.resolve() != target.parent:
            raise ValueError("Invalid project folder")
        with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as tmp:
            path = Path(tmp.name)
        try:
            shutil.copy2(file, path)
            path.replace(target)
        finally:
            path.unlink(missing_ok=True)


def finish(project, ready):
    temp, stage, soundtrack, score = ready
    with temp:
        soundtrack.build(score, stage / "mix.wav")
        studio(stage, "plan")
        publish(stage, project)
        cache = stage / ".shots"
        cache.mkdir()
        for file in (project / ".shots").glob("*.mp4"):
            if re.fullmatch("[a-f0-9]{20}.mp4", file.name) and local_file(
                project, ".shots/" + file.name
            ):
                shutil.copyfile(file, cache / file.name)
        studio(stage, "final", "--progress", str(project / "render-progress.json"))
        publish(stage, project)

"""Print just the JSON needed for one camera edit, or measure its context size."""
import argparse
import json
from pathlib import Path

DEFAULT = Path(__file__).resolve().parents[1] / "assets/koi.json"


def compact(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def contexts(film, shot_id):
    matches = [shot for shot in film["shots"] if shot["id"] == shot_id]
    if len(matches) != 1:
        raise ValueError(f"Expected one shot named {shot_id!r}")
    visual = {key: film[key] for key in ("size", "fps", "seed") if key in film}
    visual["shots"] = [{k: v for k, v in row.items() if k != "audio"} for row in film["shots"]]
    matches = [row for row in visual["shots"] if row["id"] == shot_id]
    single = {**visual, "shots": matches}
    return {k: compact(v) for k, v in [
        ("full", film), ("visual", visual), ("one_shot", single)]}


def measure(payloads, encode):
    counts = {k: len(encode(v)) for k, v in payloads.items()}
    saved = {k: n - counts["one_shot"] for k, n in counts.items() if k != "one_shot"}
    return {"encoding": "o200k_base", "tokens": counts, "tokens_saved": saved,
            "percent_saved": {k: round(100 * v/counts[k], 1) for k, v in saved.items()}}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("shot", help="Shot ID, e.g. ink")
    ap.add_argument("--film", type=Path, default=DEFAULT)
    ap.add_argument("--measure", action="store_true", help="Count with the optional tiktoken package")
    args = ap.parse_args()
    payloads = contexts(json.loads(args.film.read_text(encoding="utf-8")), args.shot)
    if args.measure:
        try:
            import tiktoken
        except ImportError:
            ap.error("Install tiktoken to use --measure")
        print(json.dumps(measure(payloads, tiktoken.get_encoding("o200k_base").encode_ordinary), indent=2))
    else:
        print(payloads["one_shot"])


if __name__ == "__main__":
    main()

"""Offline end-to-end checks. No Codex credentials or cloud calls."""

import json
import subprocess
import sys
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
sys.path.insert(0, str(SCRIPTS))
import director


def shot(sid, **fields):
    return dict(
        id=sid, beat="行进", blocking="左 → 右", move="locked", anchors="圆球", scene="stage", **fields
    )


def small():
    return dict(
        title="过桥",
        script="球跃过水面",
        size=[160, 90],
        fps=24,
        target_seconds=1,
        shots=[
            shot("01", frames=12),
            shot("02a", seconds=0.5, offset="timeline", audio=[dict(frame=1, kind="bell", dur=0.2)]),
        ],
    )


class PlanTests(unittest.TestCase):
    def test_frames_offsets_and_audio_follow_retiming(self):
        data = small()
        before = deepcopy(data)
        film = director.compile_plan(data)
        self.assertEqual(data, before)
        self.assertEqual(film["audio"][0]["at"], 13 / 24)
        data["shots"][0]["frames"] = 18
        data["target_seconds"] = 1.25
        revised = director.compile_plan(data)
        self.assertEqual(revised["audio"][0]["at"], 19 / 24)
        self.assertEqual(revised["shots"][1]["offset"], 0.75)

    def test_sequence_requires_matching_states(self):
        data = small()
        data["sequence"] = True
        data["shots"][0].update(entry="暗", exit="初亮")
        data["shots"][1].update(entry="初亮", exit="亮")
        self.assertEqual(len(director.compile_plan(data)["shots"]), 2)
        data["shots"][1]["entry"] = "亮"
        with self.assertRaisesRegex(ValueError, "preceding exit"):
            director.compile_plan(data)
        data["shots"].pop()
        with self.assertRaisesRegex(ValueError, "two connected"):
            director.compile_plan(data)

    def test_fractional_cuts(self):
        data = small()
        data["shots"] = [shot(str(i), seconds=0.1) for i in range(10)]
        cuts = [x["frames"] for x in director.compile_plan(data)["shots"]]
        self.assertEqual(sum(cuts), 24)
        self.assertEqual(set(cuts), {2, 3})

    def test_invalid_rows(self):
        for changes in [
            dict(anchors=""),
            dict(seconds=0),
            dict(audio=[dict(frame=12)]),
            dict(audio=[dict(at=-0.1)]),
            dict(frames=11),
            dict(seconds=0.01),
        ]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                data = small()
                data["shots"][0].update(changes)
                director.compile_plan(data)


class RenderTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name) / "film space"
        self.cli("init", self.root, "--example", "stage", folder=SCRIPTS)
        self.data = small()

    def cli(self, *args, folder=None, success=True):
        result = subprocess.run(
            [sys.executable, "studio.py", *args],
            cwd=folder or self.root,
            capture_output=True,
            text=True,
            timeout=45,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result.stdout

    def save(self):
        (self.root / "director.json").write_text(json.dumps(self.data), encoding="utf-8")

    def build(self):
        self.save()
        self.cli("final", "--jobs", "2")
        report = director.read(self.root / "out/final.json")
        self.assertEqual(report["frames"], 24)
        self.assertTrue(report["audio"])
        return [row["id"] for row in report["shots"] if row["reused"]]

    def test_render_revision_and_stale_audio(self):
        self.cli("plan")  # Native film.json compatibility
        (self.root / "film.json").unlink()
        self.assertEqual(self.build(), [])
        self.assertIn("过桥", (self.root / "out/director.md").read_text(encoding="utf-8"))
        self.data["shots"][1]["tracks"] = {"camera": [[0, [0, 0, 1.1, 0]]]}
        self.assertEqual(self.build(), ["01"])
        self.data["shots"][1]["audio"][0]["gain"] = 0.05
        self.assertEqual(self.build(), ["01", "02a"])
        self.cli("verify")
        with (self.root / "score.py").open("a") as f:
            f.write("\n# changed\n")
        self.cli("verify", success=False)

    def test_preserve_native_timeline_and_failed_plan(self):
        native = self.root / "film.json"
        original = native.read_bytes()
        self.save()
        self.cli("plan", success=False)
        self.assertEqual(native.read_bytes(), original)
        native.unlink()
        self.cli("plan")
        good = native.read_bytes()
        self.data["shots"][1]["id"] = "01"
        self.save()
        self.cli("plan", success=False)
        self.assertEqual(native.read_bytes(), good)
        self.data["shots"][1]["id"] = "02a"
        self.data["shots"][0]["deps"] = ["../missing.png"]
        self.save()
        self.cli("plan", success=False)
        self.assertEqual(native.read_bytes(), good)
        self.cli("init", self.root, folder=SCRIPTS, success=False)

    def test_example(self):
        pond = self.root.parent / "pond"
        self.cli("init", pond, "--example", "koi", folder=SCRIPTS)
        self.assertIn("300 frames, 54 cues", self.cli("plan", folder=pond))
        self.cli("board", "--shot", "ink", "--at", "42", folder=pond)
        self.assertTrue((pond / "out/board.jpg").is_file())

"""Source and worker contract checks. Never use an account, Metal or a GPU."""

import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import cinema  # noqa: E402
import cinema_render as render  # noqa: E402
from production import live_progress  # noqa: E402

SPEC = dict(optimizedPrompt="Snow on the river", seconds=6, aspect="16:9")
ROW = dict(id="river", action="Snow falls", camera="Follow", beat="Rain", frames=144)
SRC = "float3 shot(float2 uv,float t,float u){return float3(uv,u);}"
USE = dict(input_tokens=120, cached_input_tokens=40, output_tokens=32)


class CinemaTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name).resolve()
        self.stage = self.folder / "stage"
        self.stage.mkdir()
        self.src = self.folder / "river.metal"
        self.src.write_text(SRC)

    def plan(self, *shots, aspect="16:9"):
        return render.make_plan(
            self.folder,
            self.stage,
            dict(title="Winter", shots=list(shots)),
            dict(SPEC, aspect=aspect),
        )

    def test_validated_data_only_and_revision_round_trip(self):
        # Generated JSON cannot select a Python module or inject file dependencies.
        row = dict(ROW, scene="other", deps=["private.py"], params={"layers": []})
        for ratio, size in [
            ("16:9", [3840, 2160]),
            ("9:16", [2160, 3840]),
            ("1:1", [2880, 2880]),
        ]:
            made = self.plan(row, aspect=ratio)
            self.assertEqual(made["size"], size)
            self.assertTrue(made["single_take"])
            shot = made["shots"][0]
            self.assertEqual(shot["scene"], "danru_camera")
            self.assertEqual(
                shot["deps"], ["finish.metal", "lens.swift", "shot_river.metal"]
            )
            self.assertNotIn("layers", shot["params"])
        render.write(self.stage / "cut.json", dict(title="Winter", shots=[row]))
        self.src.unlink()
        render.copy_sources(self.stage, self.folder)
        self.assertEqual(self.src.read_text(), SRC)

    def test_boundaries_and_title(self):
        first = dict(ROW, frames=120, rig="iris")
        last = dict(ROW, frames=24, id="end", rig="title", text="Winter")
        plan = self.plan(first, last)
        self.assertTrue(plan["sequence"])
        self.assertEqual(plan["shots"][0]["exit"], plan["shots"][1]["entry"])
        for shots in [
            [dict(ROW, frames=143)],
            [dict(ROW, id="../river")],
            [dict(ROW, rig="unknown")],
            [dict(ROW, rig="title", text="Only")],
            [first, dict(last, id="River")],
            [dict(ROW, captions=[dict(start=0, end=6.1, text="late")])],
        ]:
            with self.subTest(shots=shots), self.assertRaises(render.ArtError):
                self.plan(*shots)

    def test_reject_shader_headers_and_linked_files(self):
        for code in [
            "#include <bad>",
            "kernel void other(){}",
            "while (true) {}",
            "device int* p;",
        ]:
            self.src.write_text(code)
            with self.assertRaises(render.ArtError):
                self.plan(ROW)
        self.src.unlink()
        other = self.folder / "other"
        other.write_text(SRC)
        self.src.symlink_to(other)
        with self.assertRaises(render.ArtError):
            self.plan(ROW)
        cinema.keep_sources(self.stage, self.folder)
        self.assertEqual(list((self.stage / "unfinished-sources").iterdir()), [])

    def test_reject_scope_drift_before_render(self):
        cut = dict(
            title="Snow",
            shots=[
                dict(ROW, frames=120),
                dict(ROW, id="end", frames=24, rig="title", text="One"),
            ],
            soundtrack=dict(mood="wonder", cues=[]),
        )
        render.write(self.stage / "cut.json", cut)
        (self.stage / "shot_river.metal").write_text(SRC)
        cut["shots"][1]["text"] = "Two"
        render.validate_target(self.folder, self.stage, cut, "end")
        cut["soundtrack"]["mood"] = "dark"
        with self.assertRaises(render.ArtError):
            render.validate_target(self.folder, self.stage, cut, "end")
        cut["soundtrack"]["mood"] = "wonder"
        self.src.write_text(SRC + "// changed")
        with self.assertRaises(render.ArtError):
            render.validate_target(self.folder, self.stage, cut, "end")

    def test_live_progress(self):
        render.write(self.stage / "cinema-metrics.json", dict(stage="reviewing"))
        for frames, total, stage in [
            (3, 0, "reviewing"),
            (True, 144, "reviewing"),
            (130, 144, "rendering"),
            (144, 144, "checking"),
            (150, 144, "reviewing"),
        ]:
            render.write(
                self.stage / "render-progress.json", dict(frames=frames, total=total)
            )
            actual = live_progress(self.stage, 6)
            self.assertEqual(actual["productionStage"], stage)
            self.assertEqual(
                actual.get("totalFrames"), None if stage == "reviewing" else 144
            )

    def test_review_then_correction_and_cumulative_counts(self):
        metrics = {}
        with (
            patch.object(cinema, "author", return_value=(0, USE)),
            patch.object(
                render,
                "prepare",
                side_effect=[
                    render.VisualReview("review"),
                    render.ArtError("fix"),
                    "bundle",
                ],
            ) as prep,
            patch.object(render, "finish") as finish,
        ):
            cinema.produce(self.stage, SPEC, metrics)
        finish.assert_called_once_with(self.stage, "bundle")
        self.assertEqual(
            [c.kwargs["needs_review"] for c in prep.call_args_list],
            [True, False, False],
        )
        self.assertEqual(metrics["turnStages"], ["authoring", "reviewing", "repairing"])
        self.assertEqual(metrics["productionUsage"], {k: 3 * v for k, v in USE.items()})
        self.assertNotIn("diagnostic", metrics)

    def test_failed_preflight_bounded_and_private(self):
        def fake(folder, item, failure):
            (folder / "cut.json").write_text("{}")
            (folder / "do_not_run.py").write_text("raise AssertionError")
            return 0, None

        metrics = {}
        with (
            patch.object(cinema, "author", side_effect=fake) as author,
            patch.object(render, "prepare", side_effect=render.ArtError("error")),
            patch.object(render, "finish") as finish,
            self.assertRaises(ValueError),
        ):
            cinema.produce(self.stage, SPEC, metrics)
        self.assertEqual(author.call_count, 3)
        finish.assert_not_called()
        self.assertNotIn("productionUsage", metrics)
        failed = self.stage / "unfinished-sources"
        self.assertEqual([p.name for p in failed.iterdir()], ["cut.json"])
        self.assertEqual(json.loads((failed / "cut.json").read_text()), {})


if __name__ == "__main__":
    unittest.main()

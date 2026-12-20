"""Offline checks for default production, revision compatibility and measured usage."""

import json
import os
import sys
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

ROOT = Path(os.environ.get("DIRECTOR_TEST_ROOT", Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(ROOT / "scripts"))
import production  # noqa: E402
from meter import counters  # noqa: E402

SPEC = dict(
    story="雨",
    style="wong_kar_wai",
    aspect="16:9",
    seconds=6,
    optimizedPrompt="窗外开始下雨。",
)
USAGE = dict(input_tokens=80, cached_input_tokens=12, output_tokens=5, reasoning_output_tokens=2)


class CinemaTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.jobs = production.Productions(self.root / "films")
        self.uid = "a" * 32
        self.project = self.jobs.root / self.uid
        self.project.mkdir()

    def test_defaults_and_revision_compatibility(self):
        spec = dict(
            SPEC,
            durationMode="auto",
            durationReason="单一动作",
            optimizationUsage=USAGE,
            optimizationElapsed=1.3,
        )
        with patch.object(self.jobs, "launch", side_effect=lambda item: item):
            job = self.jobs.start(spec)
            self.assertEqual(job, dict(spec, quality="cinema4k", discussion=""))
            for source in [
                job,
                SPEC,
                {k: v for k, v in SPEC.items() if k != "optimizedPrompt"},
            ]:
                self.jobs.save(dict(source, id=self.uid, state="ready", created=0))
                revision = self.jobs.modify(self.uid, "灯光更暗")
                self.assertEqual(revision.get("quality"), source.get("quality"))
                self.assertEqual(revision.get("optimizedPrompt"), source.get("optimizedPrompt"))

    def test_usage_and_brief(self):
        line = json.dumps(dict(type="turn.completed", usage=USAGE))
        self.assertEqual(counters(["", "bad", "[]", line, line]), USAGE)
        self.assertIsNone(counters(['{"type":"turn.completed","usage":{}}']))
        for field in (
            dict(quality="720p"),
            dict(durationMode=1),
            dict(durationReason="." * 301),
            dict(optimizationElapsed=float("nan")),
            dict(optimizationElapsed=True),
            dict(optimizationUsage=dict(USAGE, input_tokens=-1)),
            dict(optimizationUsage=dict(USAGE, cached_input_tokens=81)),
            dict(optimizationUsage=dict(USAGE, output_tokens=False)),
            dict(optimizationUsage=dict(USAGE, reasoning_output_tokens=6)),
        ):
            with self.subTest(field=field), self.assertRaises(ValueError):
                production.brief(dict(SPEC, **field))

    def test_only_bundled_worker_runs_and_metrics_cannot_publish_readiness(self):
        scripts = self.root / "scripts"
        scripts.mkdir()
        (self.project / "cinema.py").write_text("raise RuntimeError()")
        (self.project / "sitecustomize.py").write_text("raise SystemExit()")
        metrics = dict(
            state="ready",
            id="invalid",
            productionUsage=USAGE,
            renderElapsed=1.5,
            error="导出错误",
        )
        (scripts / "cinema.py").write_text(
            "import sys, json, pathlib\n"
            "assert sys.flags.isolated and sys.flags.dont_write_bytecode\n"
            "assert pathlib.Path.cwd() == pathlib.Path(__file__).parent.parent\n"
            "item = json.loads(sys.stdin.readline())\n"
            "assert item['state'] == 'running' and item['id'] == pathlib.Path(sys.argv[1]).name\n"
            "assert item['quality'] == 'cinema4k' and item['story'] == '雨'\n"
            f"(pathlib.Path(sys.argv[1]) / 'cinema-metrics.json').write_text({json.dumps(metrics)!r})\n"
        )
        item = dict(SPEC, quality="cinema4k", id=self.uid, created=0, state="running")
        with patch.object(production, "ROOT", self.root):
            self.jobs.run(item, self.project, time.monotonic())
        result = self.jobs.detail(self.uid)
        self.assertEqual(result["id"], self.uid)
        self.assertEqual(result["state"], "failed")
        self.assertEqual(result["error"], "导出错误")
        self.assertEqual(result["productionUsage"], USAGE)
        self.assertEqual(result["renderElapsed"], 1.5)
        self.assertGreater(result["productionElapsed"], 0)

    def test_movie_and_cache_checks(self):
        key = "a" * 20
        cache = self.project / ".shots" / f"{key}.mp4"
        cache.parent.mkdir()
        cache.write_bytes(b"clip")
        (self.project / "film.json").write_text('{"shots":[{"frames":144}]}')
        report = dict(
            size=[3840, 2160],
            shots=[dict(key=key)],
            seconds=6,
            fps=24,
            frames=144,
            audio=True,
        )
        video = dict(
            codec_type="video",
            codec_name="h264",
            width=3840,
            height=2160,
            pix_fmt="yuv420p",
            r_frame_rate="24/1",
            nb_frames="144",
            duration="6",
        )
        audio = dict(
            codec_type="audio",
            codec_name="aac",
            sample_rate="48000",
            channels=2,
            duration="6",
        )
        with patch.object(production, "movie_streams") as probe:
            probe.return_value = [video, audio]
            self.assertTrue(production.verify_direct_render(self.project, report, cinema=True))
            for streams in (
                [video],
                [video, dict(audio, duration="1")],
                [dict(video, width=1280), audio],
                [dict(video, r_frame_rate="25/1"), audio],
                [dict(video, nb_frames="143"), audio],
            ):
                probe.side_effect = [[video], streams]
                self.assertFalse(production.verify_direct_render(self.project, report, cinema=True))
            probe.side_effect = [[dict(video, width=1280)], [video, audio]]
            self.assertFalse(production.verify_direct_render(self.project, report, cinema=True))
            cache.unlink()
            self.assertFalse(production.verify_direct_render(self.project, report, cinema=True))


if __name__ == "__main__":
    unittest.main()

"""Test the real stdio protocol without consuming account usage."""

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

# The macOS job runs this same suite against the signed bundle's private worker.
ROOT = Path(os.environ.get("DIRECTOR_TEST_ROOT", Path(__file__).resolve().parents[1]))
SCRIPTS = ROOT / "scripts"
sys.path.insert(0, str(SCRIPTS))
from desktop import dispatch, optimize
from production import STYLES, Productions, brief, completed, prompt, validate_revision

SPEC = dict(story="一封未寄出的信", style="wong_kar_wai", aspect="16:9", seconds=6)
DIRECT = dict(SPEC, optimizedPrompt="从窗框外缓慢推近，雨滴沿玻璃滑落，一只手收回蓝色信封。")


class SnapshotTests(unittest.TestCase):
    def test_cancellation_during_poll(self):
        # Try to publish cancellation precisely after the film was read, before
        # the response captures active. Do not rely on the thread scheduler.
        with TemporaryDirectory() as folder:
            jobs = Productions(folder)
            uid = "a" * 32
            jobs.active = uid
            jobs.save(dict(SPEC, id=uid, created=1, state="running"))
            detail = jobs.detail

            def finish():
                if jobs.lock.acquire(blocking=False):
                    try:
                        jobs.save(dict(SPEC, id=uid, created=1, state="cancelled"))
                        jobs.active = None
                    finally:
                        jobs.lock.release()

            def read_then_finish(selected):
                film = detail(selected)
                finish()
                return film

            request = dict(action="select", id=uid)
            with patch.object(jobs, "detail", read_then_finish):
                during = dispatch(jobs, request)
            self.assertEqual(during["film"]["state"], "running")
            self.assertEqual(during["active"], uid, "Polling stopped while the film still appeared running")
            self.assertEqual(during["films"][0]["state"], "running")
            finish()
            after = dispatch(jobs, request)
            self.assertIsNone(after["active"])
            self.assertEqual(after["film"]["state"], "cancelled")
            self.assertEqual(after["films"][0]["state"], "cancelled")


class DesktopTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        self.root = root / "Films"
        self.fake = root / "codex"
        self.fake.write_text("#!/bin/sh\nexec sleep 25\n")
        self.fake.chmod(0o700)
        self.env = {**os.environ, "PATH": str(root) + os.pathsep + os.environ["PATH"]}
        self.worker = subprocess.Popen(
            [sys.executable, "-u", str(SCRIPTS / "desktop.py"), str(root / "Films")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            env=self.env,
        )
        self.addCleanup(self.close)

    def close(self):
        self.worker.stdin.close()
        self.worker.wait(timeout=8)
        self.worker.stdout.close()

    def send(self, action, **values):
        print(json.dumps(dict(action=action, **values)), file=self.worker.stdin, flush=True)
        return json.loads(self.worker.stdout.readline())

    def test_load_and_select(self):
        packet = self.send("load")
        self.assertEqual(len(packet["config"]["styles"]), 20)
        self.assertEqual(len(packet["film"]["shots"]), 3)
        self.assertEqual(packet["film"]["seconds"], 10)
        for key in STYLES:
            self.assertIn(str(STYLES[key]), prompt(brief(dict(SPEC, style=key))))
        self.assertIn("error", self.send("select", id="../director"))

    def test_bad_brief(self):
        for changes in [dict(story=" "), dict(style="../"), dict(aspect="3:2"), dict(seconds=99)]:
            self.assertIn("error", self.send("produce", brief=dict(SPEC, **changes)))
        self.assertEqual(self.send("load")["films"], [])

    def test_optimize_returns_only_approved_cli_output(self):
        self.fake.write_text(
            """#!/bin/sh
echo "CLI progress"
printf '%s\n' "$@" > "$0.args"
cat > "$0.task"
while [ "$#" -gt 1 ]; do
    if [ "$1" = "--output-last-message" ]; then
        echo "  灯箱的倒影在积水里轻轻晃动。  " > "$2"
        exit 0
    fi
    shift
done
exit 1
"""
        )
        run = subprocess.run(
            [sys.executable, "-B", str(SCRIPTS / "desktop.py"), "--optimize"],
            env=self.env,
            input=json.dumps(dict(SPEC, aspect="9:16", seconds=120)),
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, "灯箱的倒影在积水里轻轻晃动。\n")
        args = self.fake.with_suffix(".args").read_text().splitlines()
        self.assertIn("read-only", args)
        self.assertIn("--ignore-user-config", args)
        self.assertIn("shell_tool", args)
        task = self.fake.with_suffix(".task").read_text()
        self.assertIn("120 秒", task)
        self.assertIn("9:16", task)
        self.assertIn(SPEC["story"], task)
        self.assertIn("摄影机贴得太近", task)
        self.assertNotIn("SKILL.md", task)
        self.assertNotIn("Worked example", task)

    def test_all_directors_supply_distinct_visual_cues(self):
        with patch("desktop.ask_codex", return_value="已润色") as ask:
            for style in STYLES:
                self.assertEqual(optimize(dict(SPEC, style=style)), "已润色")
        cues = set()
        for call in ask.call_args_list:
            text = call.args[0].split("导演手法：\n")[1].split("\n用户输入：")[0]
            self.assertGreaterEqual(len(text.splitlines()), 5)
            cues.add(text)
        self.assertEqual(len(cues), len(STYLES))

    def test_invalid_inputs_do_not_start_a_job(self):
        with patch("desktop.ask_codex") as ask:
            with self.assertRaises(ValueError):
                optimize(dict(SPEC, style="../other"))
            ask.assert_not_called()
            ask.return_value = "  "
            with self.assertRaises(ValueError):
                optimize(SPEC)
        for value in [None, "", " \n ", 123, False, "x" * 32001, "a\0b"]:
            self.assertIn("error", self.send("produce", brief=dict(SPEC, optimizedPrompt=value)))
        self.assertEqual(self.send("load")["films"], [])

    def test_direct_job_keeps_story_but_renders_only_the_edited_prompt(self):
        packet = self.send("produce", brief=DIRECT, discussion="过期方案")
        film = packet["film"]
        self.assertEqual(film["story"], SPEC["story"])
        self.assertEqual(film["optimizedPrompt"], DIRECT["optimizedPrompt"])
        self.assertEqual(packet["films"][0]["optimizedPrompt"], DIRECT["optimizedPrompt"])
        message = prompt(film)
        self.assertIn(DIRECT["optimizedPrompt"], message)
        self.assertIn("target_seconds 6", message)
        self.assertIn("studio.py final", message)
        self.assertNotIn("studio.py verify", message)
        self.assertNotIn("studio.py plan", message)
        for text in [SPEC["story"], "过期方案", "SKILL.md", "local-production.md", "3 connected", "preview"]:
            self.assertNotIn(text, message)
        self.send("stop", id=film["id"])
        self.assertEqual(self.finished(film["id"]), "cancelled")

    def test_direct_revision_keeps_the_parent_prompt_and_cache(self):
        source = self.parent()
        metadata = source.with_suffix(".json")
        spec = json.loads(metadata.read_text())
        metadata.write_text(json.dumps(dict(spec, optimizedPrompt=DIRECT["optimizedPrompt"])))
        change = "让光斑更小"
        film = self.send("modify", id=source.name, target="ink", change=change)["film"]
        self.assertEqual(film["optimizedPrompt"], DIRECT["optimizedPrompt"])
        message = prompt(film)
        self.assertIn(change, message)
        self.assertIn("only shot ink", message)
        self.assertNotIn("preview", message)
        self.assertTrue((self.root / film["id"] / ".shots" / "test").is_file())
        self.send("stop", id=film["id"])
        self.assertEqual(self.finished(film["id"]), "cancelled")

    def test_cancel_and_retry(self):
        job = self.send("produce", brief=SPEC)
        uid = job["film"]["id"]
        self.assertEqual(uid, job["active"])
        self.assertIn("error", self.send("produce", brief=SPEC))
        self.send("stop", id=uid)
        self.assertEqual(self.finished(uid), "cancelled")
        self.fake.write_text("#!/bin/sh\nexit 0\n")
        new = self.send("produce", brief=SPEC)
        self.assertEqual(self.finished(new["film"]["id"]), "failed")
        self.assertEqual(len(self.send("load")["films"]), 2)

    def finished(self, uid):
        for _ in range(100):
            reply = self.send("select", id=uid)
            if reply["film"]["state"] == "running":
                self.assertEqual(reply["active"], uid)
            if not reply.get("active"):
                return reply["film"]["state"]
            time.sleep(0.05)
        self.fail("Production did not finish")

    def parent(self):
        uid = "b" * 32
        folder = self.root / uid
        (folder / ".shots").mkdir(parents=True)
        (folder / ".shots" / "test").write_text("cached")
        (folder / "director.json").write_bytes((SCRIPTS.parent / "assets" / "koi.json").read_bytes())
        (self.root / (uid + ".json")).write_text(
            json.dumps(dict(SPEC, id=uid, seconds=10, created=1, state="ready"))
        )
        return folder

    def test_multiple_rounds_and_local_copy(self):
        source = self.parent()
        discussion = "你：加一次闪光\n导演：在切口前。\n你：改在中段。"
        for scope in ["ink", None]:
            reply = self.send(
                "modify", id=source.name, target=scope, change="按最后方案", discussion=discussion
            )
            film = reply["film"]
            self.assertEqual(film["parent"], source.name)
            self.assertEqual(film["target"], scope)
            copied = self.root / film["id"]
            spec = json.loads((self.root / (film["id"] + ".json")).read_text())
            message = prompt(spec)
            self.assertIn("改在中段。", message)
            self.assertIn("only shot ink" if scope else "split, merge", message)
            self.assertEqual((copied / ".shots" / "test").read_text(), "cached")
            (copied / ".shots" / "test").write_text("changed")
            self.assertEqual((source / ".shots" / "test").read_text(), "cached")
            self.send("stop", id=film["id"])
            self.assertEqual(self.finished(film["id"]), "cancelled")
        self.assertIn("error", self.send("modify", id=source.name, target="bogus", change="test"))

    def test_local_edit_requires_unchanged_cuts_and_cache(self):
        before = self.parent()
        after = self.root / "copy"
        plan = json.loads((before / "director.json").read_text())
        report = dict(shots=[dict(id=s["id"], key=s["id"], reused=True) for s in plan["shots"]])
        for directory in [before, after]:
            (directory / "out").mkdir(parents=True)
            (directory / "out/final.json").write_text(json.dumps(report))
        plan["shots"][1]["beat"] = "新的表演"
        (after / "director.json").write_text(json.dumps(plan))
        validate_revision(before, after, "ink")
        report["shots"][2]["reused"] = False
        (after / "out/final.json").write_text(json.dumps(report))
        with self.assertRaisesRegex(ValueError, "lotus"):
            validate_revision(before, after, "ink")
        plan["shots"][1]["frames"] += 1
        (after / "director.json").write_text(json.dumps(plan))
        with self.assertRaisesRegex(ValueError, "边界"):
            validate_revision(before, after, "ink")


@unittest.skipUnless(
    all(shutil.which(name) for name in ("ffmpeg", "ffprobe"))
    and all(importlib.util.find_spec(name) for name in ("PIL", "numpy")),
    "The full render check runs on the offline renderer job.",
)
class DirectRenderTests(unittest.TestCase):
    def test_verified_final_without_intermediate_renders(self):
        with TemporaryDirectory() as folder:
            project = Path(folder).resolve() / "clip"
            subprocess.run(
                [sys.executable, "-B", str(SCRIPTS / "studio.py"), "init", str(project)],
                check=True,
                capture_output=True,
            )
            shutil.copyfile(ROOT / "assets/stage.py", project / "stage.py")
            plan = dict(
                title="过桥",
                script="一颗球弹向对岸。",
                size=[1280, 720],
                fps=24,
                single_take=True,
                shots=[
                    dict(
                        id="01",
                        scene="stage",
                        seconds=6,
                        beat="起跳",
                        blocking="跃起",
                        move="定",
                        anchors="球",
                    )
                ],
            )
            (project / "director.json").write_text(json.dumps(plan))
            result = subprocess.run(
                [sys.executable, "-B", "studio.py", "final"], cwd=project, capture_output=True, timeout=60
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(completed(project, DIRECT))
            self.assertFalse(completed(project, SPEC))
            self.assertFalse(completed(project, dict(DIRECT, seconds=10)))
            out = project / "out"
            report = out / "final.json"
            saved = report.read_bytes()
            report.write_text(json.dumps(dict(json.loads(saved), film_hash="forged")))
            self.assertFalse(completed(project, DIRECT))
            forged = json.loads(saved)
            forged["shots"][0]["key"] = "../forged"
            report.write_text(json.dumps(forged))
            self.assertFalse(completed(project, DIRECT))
            report.write_bytes(saved)
            for name in ("director.md", "final.jpg", "final.mp4", "final.json"):
                path = out / name
                path.rename(out / "missing")
                self.assertFalse(completed(project, DIRECT))
                (out / "missing").rename(path)
            (out / "final.mp4").write_bytes(b"fake movie")
            self.assertFalse(completed(project, DIRECT))

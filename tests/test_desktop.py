"""Test the real stdio protocol without consuming account usage."""

import json
import os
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
from desktop import dispatch
from production import STYLES, Productions, brief, prompt, validate_revision

SPEC = dict(story="一封未寄出的信", style="wong_kar_wai", aspect="16:9", seconds=6)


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
        env = {**os.environ, "PATH": str(root) + os.pathsep + os.environ["PATH"]}
        self.worker = subprocess.Popen(
            [sys.executable, "-u", str(SCRIPTS / "desktop.py"), str(root / "Films")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            env=env,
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

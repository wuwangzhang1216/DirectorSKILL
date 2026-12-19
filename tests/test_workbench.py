import json
import sys
import tempfile
import threading
import time
import unittest
from http.client import HTTPConnection
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from production import STYLES, Productions, brief, prompt
from workbench import Handler, ThreadingHTTPServer

SPEC = dict(story="一封信", style="wong_kar_wai", aspect="9:16", seconds=6)


class WorkbenchTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.server = server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.jobs = server.jobs = Productions(folder.name)
        self.origin = "http://127.0.0.1:" + str(server.server_port)
        threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def request(self, path, body=None, **headers):
        client = HTTPConnection(*self.server.server_address, timeout=5)
        self.addCleanup(client.close)
        if body is not None:
            headers.setdefault("Origin", self.origin)
            headers["Content-Type"] = "application/json"
            client.request("POST", path, json.dumps(body), headers)
        else:
            client.request("GET", path, headers=headers)
        res = client.getresponse()
        return res.status, res.read()

    def test_styles_and_validation(self):
        code, raw = self.request("/api/config")
        self.assertEqual(code, 200)
        config = json.loads(raw)
        self.assertEqual(len(config["styles"]), 20)
        self.assertEqual(len(config["demo"]["shots"]), 3)
        for key in STYLES:
            task = prompt(brief(dict(SPEC, style=key)))
            self.assertIn(str(STYLES[key]), task)
            self.assertIn("[720, 1280]", task)
        for changes in [dict(story=" "), dict(style="../"), dict(aspect="3:2"), dict(seconds=99)]:
            self.assertEqual(self.request("/api/films", dict(SPEC, **changes))[0], 400)

    def test_media_access(self):
        self.assertEqual(self.request("/api/films", SPEC, Origin="https://example.com")[0], 403)
        self.assertEqual(self.request("/api/films", Host="example.com")[0], 403)
        self.assertEqual(self.request("/../SKILL.md")[0], 404)
        code, chunk = self.request("/pond.mp4", Range="bytes=4-7")
        self.assertEqual((code, chunk), (206, b"ftyp"))
        self.assertEqual(self.request("/pond.mp4", Range="bytes=99999999-")[0], 416)
        uid = "c" * 32
        root = self.jobs.root / uid / "out"
        root.mkdir(parents=True)
        (root / "final.mp4").symlink_to(__file__)
        self.assertEqual(self.request("/media/" + uid + "/final.mp4")[0], 404)

    def test_stop_and_restart(self):
        fake = self.jobs.root / "codex"
        fake.write_text("#!/bin/sh\nexec sleep 20\n")
        fake.chmod(0o700)
        with patch.dict("os.environ", {"PATH": str(self.jobs.root) + ":/usr/bin:/bin"}):
            code, response = self.request("/api/films", SPEC)
            self.assertEqual(code, 202)
            uid = json.loads(response)["id"]
            self.assertEqual(self.request("/api/films", SPEC)[0], 400)
            self.assertEqual(self.request("/api/films/" + uid + "/cancel", {})[0], 202)
            self.wait()
            self.assertEqual(self.jobs.detail(uid)["state"], "cancelled")
            fake.write_text("#!/bin/sh\nexit 0\n")
            uid = self.jobs.start(SPEC)
            self.wait()
            self.assertEqual(self.jobs.detail(uid)["state"], "failed")
            self.assertEqual(len(Productions(self.jobs.root).list()), 2)

    def wait(self):
        until = time.monotonic() + 5
        while self.jobs.active and time.monotonic() < until:
            time.sleep(0.02)
        self.assertIsNone(self.jobs.active)

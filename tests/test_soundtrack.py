"""Verify the offline cinematic sound renderer against decoded PCM samples."""

from importlib.util import module_from_spec, spec_from_file_location
import math
from pathlib import Path
import tempfile
import unittest
import wave

import numpy as np

SOURCE = Path(__file__).resolve().parents[1] / "skills/danru-cinema/assets/soundtrack.py"
SPEC = spec_from_file_location("soundtrack", SOURCE)
soundtrack = module_from_spec(SPEC)
SPEC.loader.exec_module(soundtrack)


class SoundtrackTests(unittest.TestCase):
    def render(self, cues, mood="melancholy", seconds=2):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "mix.wav"
            soundtrack.build(dict(seconds=seconds, soundtrack=dict(mood=mood, cues=cues)), path)
            with wave.open(str(path)) as stream:
                self.assertEqual(stream.getparams()[:4], (2, 3, 48000, seconds * 48000))
                raw = np.frombuffer(stream.readframes(stream.getnframes()), dtype="u1").reshape(-1, 3)
            # Sign-extend packed little-endian 24-bit PCM.
            words = np.zeros((len(raw), 4), dtype="u1")
            words[:, 1:] = raw
            return words.view("<i4").reshape(-1, 2) / 2**31

    def test_all_cues_keep_dynamics_and_headroom(self):
        cues = [dict(kind=k, at=i * 0.34, gain=1.5) for i, k in enumerate(soundtrack.KINDS)]
        x = self.render(cues, mood="tension", seconds=6)
        self.assertLessEqual(np.max(np.abs(x)), 0.791)
        self.assertGreater(np.mean(x * x) ** 0.5, 0.065)
        self.assertTrue((x[[0, -1]] == 0).all())
        self.assertGreater(np.mean(np.abs(x[:, 0] - x[:, 1])), 0.005)

    def test_pan_attack_and_repeatability(self):
        left = [dict(kind="impact", at=0.5, pan=-1, gain=1.5)]
        x = self.render(left, mood="dark")
        y = self.render([dict(left[0], pan=1)], mood="dark")
        self.assertTrue(np.array_equal(x, self.render(left, mood="dark")))
        # Within the first 40 ms after the hit the dominant channel follows pan.
        for audio, side in [(x, 0), (y, 1)]:
            peak = np.abs(audio[24000:25920]).max(axis=0)
            self.assertGreater(peak[side], 2 * peak[1 - side])
            self.assertLess(np.abs(audio[:24000]).max(), peak[side])

    def test_ambience_without_cues(self):
        for mood in soundtrack.MOODS:
            x = self.render([], mood=mood, seconds=1)
            self.assertGreater(np.mean(x * x) ** 0.5, 0.06)

    def test_invalid_plan_keeps_existing_mix(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "mix.wav"
            path.write_bytes(b"original")
            cue = dict(kind="motor", at=1)
            for cues in (
                [dict(cue, **kw)]
                for kw in (
                    dict(at=10),
                    dict(at=math.inf),
                    dict(at=True),
                    dict(gain=-1),
                    dict(hz=math.nan),
                    dict(dur=0),
                    dict(kind="file", src="anything"),
                    dict(pan=1.1),
                )
            ):
                with self.assertRaises(ValueError):
                    soundtrack.build(dict(seconds=10, soundtrack=dict(mood="wonder", cues=cues)), path)
            with self.assertRaises(ValueError):
                soundtrack.build(dict(seconds=121, soundtrack=dict(mood="unknown")), path)
            self.assertEqual(path.read_bytes(), b"original")

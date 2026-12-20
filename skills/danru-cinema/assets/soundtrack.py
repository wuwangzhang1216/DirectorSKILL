"""Original, deterministic 48 kHz film score. No external samples or plugins."""

import math
import tempfile
import wave
from pathlib import Path

import numpy as np

RATE = 48000
TAU = 2 * np.pi
# Root frequency, chord in semitones, envelope brightness, chord movements.
MOODS = {
    "tension": (55, (0, 7, 13, 19), 0.73, (0, 1, 0, -2)),
    "dark": (36.708, (0, 12, 19, 26), 0.68, (0, -1, 3, -1)),
    "delicate": (146.832, (0, 7, 14, 24), 0.29, (0, 5, 2, -5)),
    "melancholy": (73.416, (0, 7, 15, 26), 0.44, (0, -2, -4, -5)),
    "wonder": (73.416, (0, 7, 16, 26), 0.60, (0, 5, 7, 0)),
    "bright": (110, (0, 7, 16, 24), 0.41, (0, 2, 5, 7)),
}
# Default duration and fundamental or noise colour.
KINDS = {
    "heartbeat": (1.1, 51),
    "impact": (1.55, 49),
    "pulse": (0.62, 73),
    "metal": (0.72, 306),
    "bell": (2.6, 587.33),
    "chime": (2.0, 1174.66),
    "motor": (1.3, 103),
    "sweep": (1.05, 220),
    "thunder": (3.5, 46),
    "rain": (4, 880),
    "wind": (3.6, 180),
    "train": (3.3, 92),
    "water": (3.1, 420),
    "drop": (0.56, 660),
    "horn": (2.4, 246.94),
    "strings": (4.0, 146.83),
}


def _in_range(x, low, high):
    return type(x) in (int, float) and low <= x <= high


def validate(plan):
    """Reject malformed parameters before allocating audio or opening the destination."""
    seconds = plan.get("seconds") if isinstance(plan, dict) else None
    if type(seconds) is not int or not 1 <= seconds <= 120:
        raise ValueError("Invalid film duration")
    score = plan.get("soundtrack")
    if not isinstance(score, dict) or not isinstance(score.get("mood"), str) or score["mood"] not in MOODS:
        raise ValueError("Unknown soundtrack mood")
    cues = score.get("cues", [])
    if not isinstance(cues, list) or len(cues) > 96:
        raise ValueError("Invalid soundtrack cues")
    for i, cue in enumerate(cues):
        if not isinstance(cue, dict) or not isinstance(cue.get("kind"), str) or cue["kind"] not in KINDS:
            raise ValueError(f"Invalid sound at cue {i}")
        if not _in_range(cue.get("at"), 0, seconds) or cue["at"] >= seconds:
            raise ValueError(f"Invalid time at cue {i}")
        for name, lo, hi in (
            ("dur", 0.05, 120),
            ("hz", 20, 8000),
            ("gain", 0, 2),
            ("pan", -1, 1),
        ):
            if name in cue and not _in_range(cue[name], lo, hi):
                raise ValueError(f"Invalid {name} at cue {i}")


def _ramp(u):
    x = np.clip(u, 0, 1)
    return x * x * (3 - 2 * x)


def _noise(t, rate, seed):
    """Continuous random pressure with deterministic interpolation across block edges."""
    rate = min(rate, 22300.0)
    pos = t * rate
    first, last = int(pos[0]), int(pos[-1]) + 2
    # A counter-based generator lets us seek without a separate noise buffer per layer.
    k = np.arange(first, last, dtype=np.uint32)
    k += (seed * 7919) & 0xFFFFFFFF
    k ^= k >> 16
    k *= 0x7FEB352D
    k ^= k >> 15
    k *= 0x846CA68B
    k ^= k >> 16
    return np.interp(pos, np.arange(first, last), k * (2.0 / 2**32) - 1.0)


def _bow(t, hz, tint, seed):
    phase = TAU * hz * t + 0.22 * np.sin(t * 3.77 + seed) + 0.073 * np.sin(t * 31.3)
    voice = np.zeros_like(t)
    for h in range(1, 8):
        if hz * h > 17500:
            break
        pressure = 1 + 0.15 * np.sin(t * (1.41 + h * 0.54) + h)
        amp = (1 if h % 2 else 0.6) * tint ** (h - 1) / math.sqrt(h)
        voice += amp * pressure * np.sin(phase * h * (1 + 0.000017 * h * h) + seed * h)
    return voice


def _effect(kind, t, duration, hz, seed):
    """The clock t is local to the cue, never to a render block."""
    u = t / duration
    q = TAU * hz * t
    noise = _noise(t, hz, seed)
    hiss = _noise(t, 12400, seed + 1)
    if kind in ("heartbeat", "impact", "pulse"):

        def thud(x, freq):
            x = np.maximum(x, 0.0)
            phase = TAU * freq * (x + 0.037 * (1 - np.exp(-x * 32)))
            return _ramp(x / 0.006) * np.exp(-x * 9) * (np.sin(phase) + 0.42 * np.sin(2 * phase + 0.64))

        if kind == "heartbeat":
            return 1.18 * (thud(t, hz) + 0.73 * thud(t - min(0.315, 0.43 * duration), hz * 1.23))
        if kind == "pulse":
            return 0.76 * thud(t, hz)
        return (
            1.6 * thud(t, hz)
            + 0.65 * hiss * np.exp(-t * 92)
            + 0.6 * _noise(t, 465, seed + 3) * np.exp(-u * 5)
            + 0.36 * np.sin(q * 0.77) * np.exp(-u * 3.9)
        )
    if kind in ("bell", "chime", "metal"):
        # Slightly inharmonic resonances distinguish a struck surface from a keyboard.
        modes = {
            "metal": (1.0, 1.034, 1.68, 2.51, 3.89, 5.44, 8.19, 9.7),
            "bell": (1.0, 2.01, 2.41, 3.94, 5.42),
            "chime": (1.0, 1.006, 2.68, 4.48, 6.71),
        }[kind]
        bend = TAU * hz * 0.00015 * (1.0 - np.exp(-t / 0.015))
        tone = 0.24 * hiss * np.exp(-t * 170)
        for i, ratio in enumerate(modes):
            if ratio * hz > 17200:
                break
            tone += np.sin((q + bend) * ratio + i * 0.56) * np.exp(-u * (4.6 + i * 1.75)) / (1 + 0.53 * i)
        return (0.32 if kind == "metal" else 0.20) * tone
    if kind == "motor":
        # Wheel velocity drives both rotor pitch and teeth, including braking.
        phase = TAU * min(1200, hz) * duration * (0.75 * u - 0.25 * np.sin(TAU * u) / TAU)
        teeth = _ramp((np.cos(phase / 3.45) - 0.923) * 13)
        rotor = (
            0.36 * np.sin(2 * phase + 0.11 * np.sin(8 * phase))
            + 0.156 * np.sin(6 * phase)
            + 0.072 * np.sin(13 * phase)
        )
        return (
            0.52
            * np.sin(np.pi * u) ** 0.48
            * (0.71 * rotor + 0.40 * noise + 0.15 * hiss + teeth * 0.43 * hiss)
        )
    if kind == "drop":
        # A brief entrained bubble, followed by the wider surface disturbance.
        rising = q * (1.05 + 0.42 * (1 - np.exp(-t * 85)))
        return (
            0.45 * np.exp(-t * 64.0) * (np.sin(rising) + 0.25 * np.sin(1.89 * rising))
            + 0.35 * hiss * np.exp(-t * 118)
            + 0.25 * noise * np.exp(-u * 5.6)
        )
    if kind == "strings":
        return 0.29 * np.sin(np.pi * u) ** 0.61 * _bow(t, hz, 0.69, seed)
    if kind == "horn":
        phase = q + 0.38 * np.sin(15.1 * t) + 0.6 * np.exp(-t * 20)
        chord = sum(np.sin(phase * f) for f in (1.0, 1.256, 1.493, 2.01) if hz * f < 17000)
        return 0.125 * _ramp(u / 0.12) * _ramp((1 - u) / 0.43) * chord
    motion = _noise(t, 5, seed + 5)
    if kind == "rain":
        pops = _ramp((_noise(t, 1200, seed + 4) - 0.94) / 0.059)
        return 0.10 * (noise + 0.65 * hiss) * (1 + 0.17 * motion) + 0.53 * pops * hiss
    if kind == "water":
        bubbles = np.maximum(_noise(t, 61, seed + 3), 0.0) ** 6
        return (0.142 * noise + 0.047 * hiss) * (1 + 0.29 * motion) + 0.17 * bubbles * np.sin(
            q + 2 * np.sin(t * 120)
        )
    if kind == "wind":
        return 0.21 * (noise + 0.16 * hiss) * (1 + 0.5 * motion) * np.sin(np.pi * u) ** 0.58
    if kind == "thunder":
        return (noise + 0.53 * _noise(t, 247, seed + 4)) * (1 + 0.64 * motion) * np.exp(
            -u * 3.8
        ) + 0.46 * hiss * np.exp(-t * 51)
    if kind == "train":
        joints = np.maximum(0.0, np.cos(41 * t + 0.24 * np.sin(11 * t))) ** 18
        rails = 0.23 * _noise(t, 1550, seed + 2) + 0.12 * hiss + 0.24 * np.sin(q * 1.06 - 0.036 * q * u)
        return np.sin(np.pi * u) ** 0.7 * (0.45 * noise + rails + joints * (0.49 * noise + 0.53 * hiss))
    # Sweep: a steep intake followed by a short tail of air.
    return np.sin(np.pi * u**1.6) ** 2 * (0.65 * noise + 0.24 * hiss + 0.22 * np.sin(q * (0.46 + 0.65 * u)))


def _add(mix, at, duration, pan, level, voice, attack=0.006, release=0.04):
    start = round(at * RATE)
    count = min(round(duration * RATE), len(mix) - start)
    for j in range(0, count, RATE):
        t = np.arange(j, min(j + RATE, count)) / RATE
        env = _ramp(t / attack) * _ramp((count / RATE - t) / release)
        s = voice(t) * env * level
        a = (1 + pan) * np.pi / 4
        dest = mix[start + j : start + j + len(t)]
        dest[:, 0] += s * np.cos(a)
        dest[:, 1] += s * np.sin(a)


def _bed(mix, seconds, mood):
    root, notes, colour, changes = MOODS[mood]
    phrases = max(1, round(seconds / 5.6))
    step = seconds / phrases
    for j in range(phrases):
        at = j * step
        dur = min(seconds - at, step * 1.33)
        base = root * 2 ** (changes[j % len(changes)] / 12)
        for i, note in enumerate(notes):
            for side in (-1, 1):
                # Different starts, intonation and pressure on the two sides of the orchestra.
                hz = base * 2 ** (note / 12) * (1 + side * 0.00185)
                amp = (0.132, 0.082, 0.053, 0.031)[i]
                phase = i * 2.81 + j * 0.31 + side * 0.34

                def play(t):
                    return _bow(t, hz, colour, phase)

                _add(
                    mix,
                    at + step * i * 0.043,
                    dur,
                    side * 0.54,
                    amp,
                    play,
                    step * (0.14 + 0.036 * i),
                    step * 0.32,
                )


def _room(mix):
    """Decorrelated hall tail with early reflections. Overlap-add keeps FFT size fixed."""
    n = 65536
    half = n // 2
    t = np.arange(half) / RATE
    for side in range(2):
        tail = _noise(t, 5500, side + 102) * np.exp(-t * 6.2) * _ramp((t - 0.025) / 0.03)
        tail *= 0.31 / math.sqrt(float(tail @ tail))
        for k, delay in enumerate((0.012, 0.025, 0.032, 0.047, 0.059, 0.078, 0.096)):
            tail[round((delay + side * 0.002) * RATE)] += (-1) ** k * 0.15 * math.exp(-delay * 14)
        ir = np.fft.rfft(tail, n)
        carry = np.zeros(half)
        for j in range(0, len(mix), half):
            dry = mix[j : j + half, side]
            wet = np.fft.irfft(np.fft.rfft(dry, n) * ir, n)
            dry += wet[: len(dry)] + carry[: len(dry)]
            carry = wet[half:]


def _master(mix, stream):
    # Track-wide gain keeps the dynamic relation between accents and sustained harmony.
    power = (
        sum(
            float(np.sum(block**2, dtype=np.float64))
            for block in (mix[i : i + RATE] for i in range(0, len(mix), RATE))
        )
        / mix.size
    )
    scale = 0.125 / max(1e-6, math.sqrt(power))
    for j in range(0, len(mix), RATE):
        block = mix[j : j + RATE]
        idx = np.arange(j, j + len(block))
        fade = _ramp(idx / (0.012 * RATE)) * _ramp((len(mix) - 1 - idx) / (0.10 * RATE))
        master = 0.79 * np.tanh(block * scale / 0.79) * fade[:, None]
        words = np.rint(master * 8388607).astype("<i4").view("u1").reshape(-1, 4)
        stream.writeframesraw(words[:, :3].tobytes())


def build(plan: dict, path: Path) -> None:
    """Write a complete 24-bit stereo WAV. Only the caller selects the output path."""
    validate(plan)
    seconds, score = plan["seconds"], plan["soundtrack"]
    mix = np.zeros((seconds * RATE, 2), dtype=np.float32)
    _bed(mix, seconds, score["mood"])
    for i, cue in enumerate(score.get("cues", [])):
        kind = cue["kind"]
        duration, hz = KINDS[kind]
        duration = float(cue.get("dur", duration))
        hz = float(cue.get("hz", hz))

        pan, level = cue.get("pan", 0), cue.get("gain", 1)
        diffuse = kind in ("water", "rain", "wind")
        if diffuse:
            # Expand backgrounds with independent pressure variations. Preserve hard pans.
            width = (1 - abs(pan)) * 0.72
            pans = (pan - width, pan + width)
            level *= 0.7
        else:
            pans = (pan,)
        for layer, direction in enumerate(pans):

            def play(t):
                return _effect(kind, t, duration, hz, 1000 + i * 16 + 8 * layer)

            _add(
                mix,
                cue["at"],
                duration,
                direction,
                level,
                play,
                min(0.23, 0.16 * duration) if diffuse else 0.0015,
                min(0.4 if diffuse else 0.08, duration * 0.15),
            )
    _room(mix)
    path = Path(path)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        try:
            with wave.open(tmp, "wb") as output:
                output.setparams((2, 3, RATE, 0, "NONE", "not compressed"))
                _master(mix, output)
            tmp.flush()
            Path(tmp.name).replace(path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)

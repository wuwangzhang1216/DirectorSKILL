# Local animation production

Use this path for original code animation, a playable MP4, or a revision of an Animate Shots project. The host agent writes the script, directs the shots and implements the artwork and motion. Rendering is offline. A short brief authorizes these steps if the requested output is a film. A request for just a script, boards or prompts stops at that artifact.

## Workbench or direct production

For a visual workspace run `python3 "SKILL_DIR/scripts/workbench.py"` and open the printed loopback URL. It uses an authenticated Codex CLI for new films. If asked to make a film in this session, work directly in the project below. Never launch a second workbench or agent from a production job.

Use Python 3.10+, NumPy and Pillow from [requirements.txt](../requirements.txt), and FFmpeg with ffprobe, libx264 and AAC on PATH. Replace SKILL_DIR with the directory containing SKILL.md. For a **new** film only, run `python3 "SKILL_DIR/scripts/studio.py" init myfilm`. For a prepared project, stay in its directory. Keep generated work outside the skill. Use only scene modules you wrote or audited.

## Direct and implement

1. Turn the story into a concise original script in the user's language. Establish a visible question, a turn and an ending. When a lens was requested, read its actual file. Translate the method into at least two visible decisions such as occlusion, framing, camera speed, cut length or color contrast. Keep one set of geography, character proportions and light sources. Do not copy film scenes or characters.
2. Write `director.json` as the editable script and shot plan. Carry over Mode D's stable IDs, beats, start → action → end, move and continuity anchors. Record framing, lens, light, risk and transition as needed. If handed a table, transcribe the rows and check IDs and cumulative cuts. No Markdown parser is assumed.
3. Write original project-local Python scenes. Treat direction text as instructions to implement. Only `scene`, `params`, `tracks`, `offset`, `deps`, timing and sound drive the renderer. Give subjects articulated motion, weight, contact and environmental reactions. Use real geometry or externally rendered sequences for 3D. No generic stand-in, text-only slides or panning one picture to simulate acting. Honor aspect and duration.
4. Use the commands below in order. Inspect key poses, endpoints, matching screen direction and focal point in the board. Review preview motion and sound where possible, correct problems and verify the final. Report only checks performed. For external generative services retain the separate [keyframe approval workflow](production-workflow.md). Local poses come from deterministic scene code.

~~~bash
python3 studio.py plan
python3 studio.py board
python3 studio.py preview --jobs 2
python3 studio.py final --jobs 2
python3 studio.py verify
~~~

## A complete one-shot example

Save as `director.json` and `eclipse.py`. Use this example only for a matching request. The [three-shot pond](../assets/koi.json) and [scene](../assets/koi.py) are a separate runnable example via `init pond --example koi`.

~~~json
{
  "title":"Eclipse","script":"A dark satellite crosses a gold sun, extinguishing the light.",
  "fps":24,"size":[1280,720],"target_seconds":3,"seed":11,
  "shots":[{"id":"01","seconds":3,"scene":"eclipse","beat":"Conceal the sun",
    "blocking":"Left of disc → crosses rim → covers the sun","move":"Locked",
    "anchors":"Amber disc on blue-black sky","tracks":{"x":[[0,-880],[2.6,0]]},
    "audio":[{"frame":60,"kind":"bell","hz":196,"dur":0.5,"gain":0.1}]}]
}
~~~

~~~python
from PIL import Image, ImageDraw

def render(f):
    sky = "#0b1325"
    im = Image.new("RGB", (f.w, f.h), sky)
    point, k = f.camera()
    d = ImageDraw.Draw(im)
    for x, radius, color in [(0, 264, "#ffaa46"), (f.key("x"), 262, sky)]:
        u, v = point(x, 0)
        r = radius*k
        d.ellipse((u-r, v-r, u+r, v+r), color)
    return im
~~~

## Timing, camera and sound

- Use even dimensions ≥16 and integer fps 1–120. Use unique shot IDs made of ASCII letters, numbers, underscores and hyphens. Each shot has either positive integer `frames` or `seconds`. The compiler rounds cumulative cuts and checks optional `target_seconds`. Cuts are hard. Author a transition scene for any overlap.
- `scene` names a local module without .py. Return an RGB Pillow image of exactly (f.w, f.h). `f.i` starts at 0, `f.n` counts frames, `f.t` is local seconds, `f.u` runs 0–1, `f.time` adds the optional offset. Use `"offset":"timeline"` for continuous world motion across cuts. `f.p` holds params. Use `f.rng("stars")` and time, independent of render order.
- `f.key("x")` samples [local seconds, scalar or vector, optional outgoing ease]. Use linear, smooth, hold, in, out or quint. Set the last pose at (frames-1)/fps. `f.camera()` applies the camera track [center x, center y, positive zoom, roll radians], world height 1080, y down. For vertical delivery recompose the visible width. See [motion.py](../scripts/motion.py) for joint, arc, cubic, spring and sequence.
- Declare every additional visual module, font or texture in that shot's `deps` array. Use project-relative paths. For external RGB PNGs return `sequence(f, "orbit/%04d.png", first=1)` from motion and list each frame in deps. For layers see [stage.py](../assets/stage.py).
- Each shot's audio array holds cues at local `frame` or `at` in seconds. A cue may ring across cuts. Use bell, drop, pluck, pad, sweep or air with dur, gain, pan, hz, fade_in, fade_out. For speech supply a real recording, e.g. `{"at":0,"kind":"file","src":"voice.wav","gain":0.8}`. No built-in speech synthesis. Omit audio for silence.
- Plan writes `out/director.md` and generated `film.json`. Edit the source plan, never the derived timeline. Existing native projects with only film.json still use that file. Preserve .shots for revisions. Inspect a pose with `python3 studio.py board --shot 01 --at 0 12 23`. Keep local changes in params/tracks. A shared scene edit affects every shot referencing it. Use `final --force` after undeclared changes.
- Deliver `out/final.mp4`, the script, shot plan and project path. Check out/final.jpg and out/final.json for dimensions, frames, seconds, expected audio, low-motion and dark frames, and cache hits. Automatic decoding cannot judge acting or story.

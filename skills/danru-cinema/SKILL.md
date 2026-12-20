---
name: danru-cinema
description: Author original cinematic 4K procedural animation for Danru on Mac with Metal, synchronized stereo sound and editable Animate Shots projects. Use for a new film or a revision through the Danru production worker, including automatic timing. Excludes editing existing live footage.
---

# Danru Cinema

Inside Danru, deliver the creative source files below. The host supplies the optics, native renderer, frame clock, soundtrack, master encoding and verification. The selected duration is locked at this point. In a separate DirectorSKILL checkout see [the bridge](references/bridge.md) for invocation.

## Direct the frame

Stage the approved action in a tangible world. Pick the most revealing angle, motivate camera acceleration, choreograph a readable change and leave time for its consequence. Keep the requested shot or take structure. For long scripts, connect coverage through matching geometry, an eyeline, a sound or a movement. A source can cover several internal beats. Keep the visual hierarchy clean at thumbnail scale.

Build original geometry and materials in Metal shading language. Use perspective, occlusion, actual depth, motivated key and rim lighting, cast or contact shadows, roughness, layered reflections and atmospheric extinction. Anchor microtexture to surfaces. Resolve silhouettes, anatomy and contact before adding grain or effects. Show weight through anticipation and follow-through. Use articulated motion for people. Avoid stills, generic silhouettes without detail, pans over flat art, diagrammatic symbols, captions standing in for action and arbitrary UI. Sync original stereo cues with the moving image.

## Deliverable in the working directory

Write only a UTF-8 file called 'cut.json' and one UTF-8 Metal source per custom shot. No shell scripts, Python, outside files or network. No external assets, skill loading or agents. No rendering or compilation in the authoring sandbox. The host checks and renders after you return. Do not claim to have rendered it.

The following is a format example for a 6 second film. Use descriptive shot IDs of 1 to 28 ASCII letters, digits or underscores. Keep times in seconds and unique IDs. Frame counts are integers summing to the requested duration times 24.

~~~json
{
  "title": "Low tide",
  "shots": [
    {"id":"tide","frames":144,"beat":"Retreat","action":"Foam uncovers a key","camera":"Low tracking push","look":"wide"}
  ],
  "soundtrack":{"mood":"delicate","cues":[{"at":0.1,"kind":"water","dur":5.8,"pan":0.2}]}
}
~~~

For a shot with ID 'tide', write 'tide.metal' containing just helper functions and this function signature.

~~~cpp
float3 shot(float2 uv, float t, float u) {
    // Replace with original scene. This line illustrates the return type only.
    return float3(0.0);
}
~~~

The origin is center, +y points up, visible y spans -0.5 to +0.5. X spans plus/minus half the requested width/height ratio. t is local time in seconds. u varies from 0 to 1 across this shot. Return finite linear RGB radiance. Typical shadows 0.002, midtones 0.12, luminous highlights 1 to 12. The native pass adds exposure sampling, bloom, halation, lens aberration, film curve and grain. Use look "macro" only for deliberate shallow edge focus, otherwise use "wide". Original scene code is the default.

The host provides metal_stdlib and namespace metal. Write standalone scalar/vector functions, literal constant tables and bounded for loops. Pass function arguments by value. No preprocessor, headers, system resources, buffers, kernels, texture types, pointers, atomics or unbounded loops. No GLSL idioms such as vec3, mod or atan(y,x). Use float3, fmod, atan2, explicit float casts and float literals. Avoid reserved identifiers such as half, thread, kernel, constant, vertex, fragment, sample and metal. Never assign to a swizzle with repeated channels. Use 1.0-smoothstep(low,high,x) for descending curves. Prefer analytical intersections, SDFs and economical noise, preserving temporal stability.

For a genuine match to the action, two stock 3D rigs are also available instead of a custom source. Set "rig":"iris" for a cold mechanical aperture awakening red or "rig":"habitats" for a receding aerial of green enclosures on an industrial planet at dawn. Each is a full moving composition scaled to the shot duration. Omit the rig field on custom shots. For a requested black end card only, set "rig":"title","text":"Title","subtitle":"Optional line". For spoken beats on any shot, optional "captions":[{"start":0.25,"end":2.5,"text":"One short line"}] uses local seconds. Only add words the story needs. Text is composited by the host. Do not draw letters in a shader.

On a host-requested visual review, use the view_image tool to inspect the provided proof.jpg once. This sheet contains actual test frames, labelled by shot ID. Assess scale, anatomy, readable silhouettes, lighting and material separation. Fix weak imagery in the source. Preserve narrative, shot boundaries and successful shots. For a targeted change edit only the assigned shot. Do not regenerate or edit the sheet. Do not run a renderer.

Choose mood tension, dark, delicate, melancholy, bright or wonder. Supply 1 to 96 event cues timed in **global** seconds. Allowed kind values are heartbeat, impact, pulse, metal, bell, chime, motor, sweep, thunder, rain, wind, train, water, drop, horn and strings. Optional gain 0 to 2 (default 1), dur 0.05 to 120, pan -1 to 1 and hz 20 to 8000. Use space, ambient presence and restraint. No synthesized dialogue.

On revision preserve stable IDs, timings and unmodified source. A targeted revision edits only its shot and corresponding source, retaining the soundtrack and all other rows unchanged.

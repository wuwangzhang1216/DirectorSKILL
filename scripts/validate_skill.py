#!/usr/bin/env python3
"""Validate the skill package against the Agent Skills spec and repo contracts.

Deterministic checks live here, not in prose: frontmatter limits, registry
freshness, director-module schema, eval references, and internal links.
Run locally before a PR; CI runs the same command.

Usage: python3 scripts/validate_skill.py
Exit 0 = clean. Every failure prints one line and the exit code is 1.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STYLES = ROOT / "references" / "director_styles"

FAILURES: list[str] = []


def fail(message: str) -> None:
    FAILURES.append(message)


def load_yaml(text: str):
    import yaml

    return yaml.safe_load(text)


def frontmatter(path: Path) -> dict | None:
    text = path.read_text(encoding="utf-8")
    m = re.match(r"^---\n(.*?)\n---\n", text, re.DOTALL)
    if not m:
        fail(f"{path.relative_to(ROOT)}: missing YAML frontmatter")
        return None
    try:
        data = load_yaml(m.group(1))
    except Exception as exc:  # noqa: BLE001 - report, don't crash the suite
        fail(f"{path.relative_to(ROOT)}: frontmatter is not valid YAML ({exc})")
        return None
    if not isinstance(data, dict):
        fail(f"{path.relative_to(ROOT)}: frontmatter is not a mapping")
        return None
    return data


# --- SKILL.md against the Agent Skills spec ---------------------------------

def check_skill_md() -> str | None:
    data = frontmatter(ROOT / "SKILL.md")
    if data is None:
        return None
    name = data.get("name", "")
    if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", str(name)) or len(str(name)) > 64:
        fail(f"SKILL.md: name {name!r} violates spec (lowercase, hyphens, <=64 chars)")
    description = str(data.get("description", ""))
    if not description:
        fail("SKILL.md: description is empty")
    elif len(description) > 1024:
        fail(f"SKILL.md: description is {len(description)} chars, spec cap is 1024")
    compatibility = data.get("compatibility")
    if compatibility is not None and len(str(compatibility)) > 500:
        fail("SKILL.md: compatibility exceeds 500 chars")
    body_lines = (ROOT / "SKILL.md").read_text(encoding="utf-8").count("\n")
    if body_lines > 500:
        fail(f"SKILL.md: {body_lines} lines, spec recommends <=500")
    version = (data.get("metadata") or {}).get("version")
    if not version:
        fail("SKILL.md: metadata.version missing")
    return str(version) if version else None


# --- Director modules ---------------------------------------------------------

EXPECTED_SECTIONS = [
    "## 一句话镜头 / Lens in one line",
    "## 适用场景",
    "## 反例：这不是什么 / What this lens is NOT",
    "## 核心风格关键词",
    "## 叙事方法",
    "## 镜头语言",
    "## 灯光与色彩",
    "## 剪辑节奏",
    "## 声音与音乐",
    "## 人物与表演",
    "## 风格参数 / Style parameters",
    "## 可迁移拍摄清单",
    "## 提示词模板 / Prompt templates",
    "## 落地示例 / Worked example",
]

EXPECTED_PARAM_KEYS = {
    "style_id", "lens_kit_mm", "camera", "shot_size_bias", "composition",
    "lighting", "palette", "editing", "sound", "performance",
    "aspect_bias", "ai_video", "negative_prompt_adds",
}
EXPECTED_NESTED = {
    "camera": {"prefer", "avoid", "motion_budget", "height"},
    "lighting": {"key_quality", "key_ratio", "motivation", "signature"},
    "palette": {"dominant", "accent", "saturation", "contrast"},
    "editing": {"avg_shot_length_s", "transition_bias", "coverage_style"},
    "sound": {"music", "ambience", "dialogue", "silence_use"},
    "performance": {"register", "blocking"},
    "ai_video": {"clip_duration_s", "prompt_bias", "risk"},
}

PROMPT_LABELS = [
    "镜头设计简报（中文，用于 Step 5 导演本与 Step 7 分镜）：",
    "Image-to-video motion prompt（英文，用于 Step 10，接关键帧）：",
    "Keyframe / still prompt（英文，用于 Step 8，接图像模型）：",
]


def check_modules() -> list[str]:
    ids: list[str] = []
    for path in sorted(STYLES.glob("[0-9][0-9]_*.md")):
        rel = path.relative_to(ROOT)
        text = path.read_text(encoding="utf-8")
        data = frontmatter(path)
        if data is not None:
            for key in ("name", "title", "description"):
                if not data.get(key):
                    fail(f"{rel}: frontmatter missing {key}")
        positions = []
        for section in EXPECTED_SECTIONS:
            idx = text.find("\n" + section)
            if idx == -1:
                fail(f"{rel}: missing section {section!r}")
            positions.append(idx)
        if positions == sorted(positions) and -1 not in positions:
            pass
        elif -1 not in positions:
            fail(f"{rel}: sections out of order")
        for label in PROMPT_LABELS:
            if text.count(label) != 1:
                fail(f"{rel}: prompt label {label!r} appears {text.count(label)} times, want 1")
        m = re.search(r"```yaml\n(style_id:.*?)\n```", text, re.DOTALL)
        if not m:
            fail(f"{rel}: no 风格参数 YAML block")
            continue
        try:
            params = load_yaml(m.group(1))
        except Exception as exc:  # noqa: BLE001
            fail(f"{rel}: 风格参数 YAML does not parse ({exc})")
            continue
        if set(params) != EXPECTED_PARAM_KEYS:
            fail(f"{rel}: 风格参数 keys {sorted(params)} != expected {sorted(EXPECTED_PARAM_KEYS)}")
        for parent, keys in EXPECTED_NESTED.items():
            if set(params.get(parent) or {}) != keys:
                fail(f"{rel}: {parent} keys {sorted(params.get(parent) or {})} != {sorted(keys)}")
        ids.append(str(params.get("style_id")))
    return ids


def check_registry(module_ids: list[str]) -> None:
    result = subprocess.run(
        [sys.executable, str(ROOT / "scripts" / "build_registry.py"), "--check"],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        fail(result.stdout.strip() or "director registry is stale")
    registry = load_yaml((ROOT / "references" / "director-registry.yaml").read_text(encoding="utf-8"))
    registry_ids = [d["id"] for d in registry["directors"]]
    if sorted(registry_ids) != sorted(module_ids):
        fail("registry ids do not match module style_ids on disk")
    for entry in registry["directors"]:
        if not (ROOT / "references" / entry["file"]).exists():
            fail(f"registry: {entry['file']} does not exist")


# --- Evals + links --------------------------------------------------------------

def check_evals(version: str | None) -> None:
    path = ROOT / "evals" / "evals.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        fail(f"evals/evals.json: does not parse ({exc})")
        return
    if version and str(data.get("version")) != version:
        fail(f"evals version {data.get('version')} != SKILL.md version {version}")
    seen = set()
    for case in data.get("evals", []):
        if case["id"] in seen:
            fail(f"evals: duplicate id {case['id']}")
        seen.add(case["id"])
        for load in case.get("loads", []):
            if not (ROOT / load).exists():
                fail(f"evals {case['id']}: loads missing file {load}")
        if not case.get("assertions"):
            fail(f"evals {case['id']}: no assertions")


def check_links() -> None:
    link_re = re.compile(r"\]\(([^)]+)\)")
    for path in ROOT.rglob("*.md"):
        if ".git" in path.parts:
            continue
        for target in link_re.findall(path.read_text(encoding="utf-8")):
            target = target.split("#")[0].strip()
            if not target or "://" in target or target.startswith("mailto:"):
                continue
            if not (path.parent / target).resolve().exists():
                fail(f"{path.relative_to(ROOT)}: broken link {target}")


def main() -> int:
    version = check_skill_md()
    module_ids = check_modules()
    check_registry(module_ids)
    check_evals(version)
    check_links()
    if FAILURES:
        print(f"{len(FAILURES)} failure(s):")
        for message in FAILURES:
            print(f"  - {message}")
        return 1
    print(f"OK: skill valid, {len(module_ids)} director modules, registry fresh")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

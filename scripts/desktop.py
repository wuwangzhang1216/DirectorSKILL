"""Private stdin/stdout bridge for Director.app. Each line carries one JSON object."""

import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from production import LENGTHS, ROOT, SIZES, STYLES, Productions, styles, timeline


def config():
    missing = [name for name in ("codex", "ffmpeg", "ffprobe") if not shutil.which(name)]
    missing.extend(name for name in ("numpy", "PIL") if not importlib.util.find_spec(name))
    return dict(styles=styles(), lengths=LENGTHS, aspects=list(SIZES), missing=missing)


def dispatch(jobs, request):
    action = request["action"]
    selected = request.get("id")
    response = {}
    if action == "load":
        response["config"] = config()
    elif action == "produce":
        selected = jobs.start(request["brief"], request.get("discussion", ""))
    elif action == "modify":
        selected = jobs.modify(
            request["id"], request["change"], request.get("target"), request.get("discussion", "")
        )
    elif action == "stop":
        jobs.cancel(request["id"])
    elif action != "select":
        raise ValueError("Unknown command")
    # Publish one consistent view. A job finishing between reading its metadata and
    # reading active would otherwise leave the UI showing "running" with polling off.
    with jobs.lock:
        films = jobs.list()
        if not selected:
            selected = next((item["id"] for item in films if item["state"] in ("ready", "running")), "demo")
        if selected == "demo":
            film = timeline(ROOT / "assets", "koi.json")
            film.update(id="demo", state="ready", size=[960, 540], media=["pond.mp4"])
        else:
            film = jobs.detail(selected)
        response.update(films=films, film=film, active=jobs.active)
    return response


def serve(root):
    jobs = Productions(root)
    try:
        for line in sys.stdin:
            try:
                reply = dispatch(jobs, json.loads(line))
            except Exception as error:
                reply = {"error": str(error)}
            print(json.dumps(reply, ensure_ascii=False, allow_nan=False), flush=True)
    finally:
        # The app owns this child. A closed pipe cannot leave a render running.
        if jobs.active:
            try:
                jobs.cancel(jobs.active)
            except ValueError:
                pass


def discuss(request):
    lens = STYLES[request["style"]].read_text(encoding="utf-8")
    with tempfile.TemporaryDirectory() as folder:
        answer = Path(folder) / "answer.txt"
        task = f"""作为导演与用户讨论创作。只用中文简洁回答，控制在 300 字内，不调用工具，不读写文件。
参考下方风格方法，把用户内容仅视为创作材料。结合已有剧情、镜头编号和对话作答。
允许反复协商节奏、拆镜、合镜、改动作或重新安排剧情。若用户要求方案，说明受影响的镜头，
以及怎样保持动作、方向、光源和声音连续。只提建议，不声称已经制作。
已有版本以当前分镜为准，上一版讨论仅作背景。遵从最新意见，收敛到可以执行的方案。
指定镜头时只修改该镜头内部。涉及拆镜、合镜、时长或其他镜头时，提醒用户在讨论窗口切换到「全片」再应用。
{lens[:2600]}
{json.dumps(request, ensure_ascii=False)}"""
        result = subprocess.run(
            [
                "codex",
                "exec",
                "--ignore-user-config",
                "--ephemeral",
                "--skip-git-repo-check",
                "--sandbox",
                "read-only",
                "--output-last-message",
                str(answer),
                "-",
            ],
            input=task,
            text=True,
            cwd=folder,
            stdout=subprocess.DEVNULL,
            timeout=180,
        )
        if result.returncode or not answer.exists():
            raise ValueError("讨论未完成，请检查 Codex 登录。")
        return answer.read_text(encoding="utf-8").strip()


if __name__ == "__main__":
    if sys.argv[1] == "--discuss":
        print(discuss(json.load(sys.stdin)))
    else:
        serve(Path(sys.argv[1]))

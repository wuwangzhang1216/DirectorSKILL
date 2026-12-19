"""Loopback-only viewer and production controls for Cinematic Director."""

import argparse
import errno
import importlib.util
import json
import mimetypes
import re
import shutil
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

from production import (
    LENGTHS,
    MEDIA,
    ROOT,
    SIZES,
    Productions,
    local_file,
    styles,
    timeline,
)

WEB = ROOT / "web"
ID = r"[0-9a-f]{32}"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def respond(self, code, data):
        body = json.dumps(data, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'",
        )
        super().end_headers()

    def allowed(self, write=False):
        host = self.headers.get("Host")
        if host not in (f"127.0.0.1:{self.server.server_port}", f"localhost:{self.server.server_port}"):
            return False
        if write:
            return (
                self.headers.get("Origin") == "http://" + host
                and self.headers.get_content_type() == "application/json"
            )
        return True

    def do_POST(self):
        if not self.allowed(True):
            return self.respond(403, {"error": "仅允许从本机工作台提交"})
        jobs = self.server.jobs
        try:
            length = int(self.headers.get("Content-Length", 0))
            if not 1 <= length <= 32768:
                raise ValueError("请求大小无效")
            data = json.loads(self.rfile.read(length))
            if not isinstance(data, dict):
                raise ValueError("无效的参数")
            if self.path == "/api/films":
                return self.respond(202, {"id": jobs.start(data)})
            match = re.fullmatch("/api/films/(" + ID + ")/cancel", self.path)
            if match:
                jobs.cancel(match[1])
                return self.respond(202, {})
        except ValueError as exc:
            return self.respond(400, {"error": str(exc)})
        except (OSError, subprocess.SubprocessError):
            return self.respond(500, {"error": "工程初始化失败，请检查项目目录和依赖"})
        self.respond(404, {})

    def do_GET(self):
        if not self.allowed():
            return self.respond(403, {})
        path = urlsplit(self.path).path
        jobs = self.server.jobs
        try:
            if path == "/api/config":
                demo = timeline(ROOT / "assets", "koi.json")
                demo.update(id="demo", state="ready", size=[960, 540], media=["pond.mp4"])
                return self.respond(
                    200,
                    dict(
                        styles=styles(),
                        aspects=list(SIZES),
                        lengths=LENGTHS,
                        folder=str(jobs.root),
                        demo=demo,
                        missing=[n for n in ("codex", "ffmpeg", "ffprobe") if not shutil.which(n)]
                        + [n for n in ("numpy", "PIL") if not importlib.util.find_spec(n)],
                    ),
                )
            if path == "/api/films":
                return self.respond(200, jobs.list())
            match = re.fullmatch("/api/films/(" + ID + ")", path)
            if match:
                return self.respond(200, jobs.detail(match[1]))
            if path in ("/", "/app.js", "/style.css", "/pond.mp4"):
                return self.serve(WEB / ("index.html" if path == "/" else path[1:]))
            match = re.fullmatch("/media/(" + ID + r")/([a-z.0-9]+)", path)
            if match and match[2] in MEDIA:
                media = local_file(jobs.root / match[1], "out/" + match[2])
                if media:
                    return self.serve(media)
        except (ConnectionResetError, BrokenPipeError):
            return
        except (ValueError, OSError, KeyError):
            pass
        self.respond(404, {"error": "找不到这个项目或文件"})

    def serve(self, path):
        with path.open("rb") as src:
            size = path.stat().st_size
            first, last = 0, size - 1
            requested = self.headers.get("Range")
            if requested:
                match = re.fullmatch(r"bytes=(\d*)-(\d*)", requested)
                if match and match[1]:
                    first = int(match[1])
                    if match[2]:
                        last = min(last, int(match[2]))
                elif match and match[2]:
                    first = max(0, size - int(match[2]))
                else:
                    first = size
                if first > last:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers()
                    return
            self.send_response(206 if requested else 200)
            self.send_header("Content-Type", mimetypes.guess_type(path)[0] or "application/octet-stream")
            self.send_header("Accept-Ranges", "bytes")
            remaining = last - first + 1
            self.send_header("Content-Length", str(remaining))
            if requested:
                self.send_header("Content-Range", f"bytes {first}-{last}/{size}")
            self.end_headers()
            src.seek(first)
            while remaining:
                chunk = src.read(min(remaining, 65536))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--open", action="store_true", help="Open the local workbench in your browser")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--projects", type=Path, default=Path.home() / "Movies/DirectorSKILL")
    args = parser.parse_args()
    try:
        server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    except OSError as exc:
        if exc.errno != errno.EADDRINUSE:
            raise
        if args.open:
            import webbrowser
            from http.client import HTTPConnection

            conn = HTTPConnection("127.0.0.1", args.port, timeout=2)
            try:
                conn.request("GET", "/api/config")
                reply = json.loads(conn.getresponse().read(51200))
                if reply.get("folder") == str(args.projects.expanduser().resolve()) and "demo" in reply:
                    webbrowser.open(f"http://127.0.0.1:{args.port}/")
                    return
            except (OSError, ValueError, AttributeError):
                pass
            finally:
                conn.close()
        parser.error("Port in use. Choose another with --port.")
    with server:
        server.jobs = Productions(args.projects)
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"{url}  ·  {server.jobs.root}", flush=True)
        if args.open:
            import webbrowser

            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            if server.jobs.active:
                server.jobs.cancel(server.jobs.active)


if __name__ == "__main__":
    main()

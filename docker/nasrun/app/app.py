"""Status page of the nasrun jobs: what runs, for how long, with which resources.

Reads the job folders written by nasrun-agent (mounted read-only) and has no
Docker access. A stop request is a file dropped in the requests folder; the
job's supervisor picks it up within a few seconds.
"""
import json
import os
import re
import shlex
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

JOBS = Path(os.environ.get("JOBS_DIR", "/jobs"))
REQUESTS = Path(os.environ.get("REQUESTS_DIR", "/requests"))
PORT = int(os.environ.get("PORT", "8240"))
INDEX = (Path(__file__).parent / "index.html").read_bytes()
JOB_ID = re.compile(r"^[A-Za-z0-9_.-]{1,40}$")
ACTIVE = {"queued", "pull", "build", "setup", "running"}
LOG_LINES = 40


def read(path, default=""):
    try:
        return path.read_text(errors="replace").strip()
    except OSError:
        return default


ANSI_C = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "e": "\x1b", "f": "\f", "v": "\v",
          "\\": "\\", "'": "'", '"': '"', "?": "?"}


def unquote_bash(value):
    """One value written by bash printf %q: plain, backslash-escaped or $'...'."""
    if value.startswith("$'") and value.endswith("'"):
        raw, out, i = value[2:-1].encode(), bytearray(), 0
        while i < len(raw):
            c = chr(raw[i])
            if c == "\\" and i + 1 < len(raw):
                n = chr(raw[i + 1])
                if n == "x":
                    m = re.match(rb"[0-9A-Fa-f]{1,2}", raw[i + 2:])
                    out.append(int(m.group(), 16)); i += 2 + len(m.group()); continue
                if n in "01234567":
                    m = re.match(rb"[0-7]{1,3}", raw[i + 1:])
                    out.append(int(m.group(), 8) & 255); i += 1 + len(m.group()); continue
                out += ANSI_C.get(n, "\\" + n).encode(); i += 2; continue
            out.append(raw[i]); i += 1
        return out.decode(errors="replace")
    try:
        parts = shlex.split(value)
        return parts[0] if parts else ""
    except ValueError:
        return value


def job_env(path):
    """KEY=value lines written with bash printf %q."""
    env = {}
    for line in read(path).splitlines():
        key, _, value = line.partition("=")
        env[key] = unquote_bash(value)
    return env


def readable_command(cmd):
    """The command is POSIX-quoted for sh -c; show its words without the quotes."""
    try:
        return " ".join(shlex.split(cmd))
    except ValueError:
        return cmd


def log_tail(path):
    try:
        with path.open("rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(0, f.tell() - 16384))
            lines = f.read().decode(errors="replace").splitlines()
    except OSError:
        return []
    return lines[-LOG_LINES:]


def job(d):
    env = job_env(d / "job.env")
    status = read(d / "status", "?")
    now = time.time()
    started = read(d / "started")
    ended = read(d / "ended")
    start = float(started) if started else None
    stats = None
    if (d / "stats.json").exists():
        try:
            stats = json.loads(read(d / "stats.json"))
        except ValueError:
            stats = None
    out = env.get("OUT_NAS") or env.get("OUT_MAC") or ""
    return {
        "id": d.name,
        "name": env.get("NAME", d.name),
        "status": status,
        "active": status in ACTIVE,
        "toFetch": status not in ACTIVE and env.get("FETCH") == "1",
        "elapsed": int((float(ended) if ended else now) - start) if start else 0,
        "image": env.get("IMAGE") or "Dockerfile",
        "command": readable_command(env.get("CMD", "")),
        "network": env.get("NET") == "bridge",
        "cpus": env.get("CPUS", ""),
        "memory": env.get("MEM", ""),
        "timeout": int(env.get("TIMEOUT") or 0),
        "tries": int(read(d / "tries", "1") or 1),
        "output": out,
        "keep": env.get("KEEP") == "1",
        "stopRequested": (REQUESTS / f"{d.name}.stop").exists() or (d / "stopped").exists(),
        "stats": stats and {
            "cpu": stats.get("CPUPerc", ""),
            "memory": stats.get("MemUsage", ""),
            "memoryPercent": stats.get("MemPerc", ""),
            "pids": stats.get("PIDs", ""),
        },
        "log": log_tail(d / "run.log"),
    }


def jobs():
    found = []
    for d in JOBS.iterdir() if JOBS.is_dir() else []:
        if d.is_dir() and (d / "job.env").exists():
            try:
                found.append(job(d))
            except OSError:
                continue  # deleted while reading
    found.sort(key=lambda j: (not j["active"], -j["elapsed"] if j["active"] else 0, j["name"].lower()))
    return found


class Handler(BaseHTTPRequestHandler):
    server_version = "nasrun-page"

    def send(self, code, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", f"{kind}; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path in ("/", "/index.html"):
            self.send(200, INDEX, "text/html")
        elif self.path == "/api/jobs":
            self.send(200, {"now": int(time.time()), "jobs": jobs()})
        elif self.path == "/api/health":
            self.send(200, {"ok": JOBS.is_dir()})
        else:
            self.send(404, {"error": "introuvable"})

    def do_POST(self):
        # Same-origin fetch only: a cross-site form cannot set this header
        if self.headers.get("X-Requested-With") != "nasrun":
            return self.send(403, {"error": "requête refusée"})
        m = re.fullmatch(r"/api/jobs/([^/]+)/stop", self.path)
        if not m or not JOB_ID.match(m.group(1)) or not (JOBS / m.group(1) / "job.env").exists():
            return self.send(404, {"error": "job introuvable"})
        (REQUESTS / f"{m.group(1)}.stop").touch()
        self.send(202, {"ok": True})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()

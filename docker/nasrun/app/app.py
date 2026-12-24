"""Vigie, the status page of the NAS: what runs, for how long, with which resources.

Reads the job folders written by nasrun-agent (mounted read-only) and has no
Docker access. A stop request is a file dropped in the requests folder; the
job's supervisor picks it up within a few seconds.

Also shows what Claude Code on the NAS (stack claude) is doing: its
conversations are read from their transcripts, mounted read-only, and its
usage from a file the claude container writes every few seconds. A task sent
from the Mac (nas-claude skill) can be stopped: the request is an empty file
that task-runner, in the claude container, picks up within a few seconds.
Such a task can also be paused (its background programs frozen, Claude's run
ended) and resumed the same way: <id>.pause and <id>.resume files.
Whether such a task still works is task-runner's call, not the end of the turn
(Claude ends a turn at each wait for a background program or subagent): its
run lives while tasks/<id>.pid is there without .exit, .stopped or .paused,
and task-runner touches tasks/<id>.alive every minute while it does, so a
restart of the claude container never leaves it « en cours » (this page cannot
see the processes of that container). App conversations are over at the end
of their turn.

A chain (tasks that each launch the next one, such as a long research doing
one iteration per task; tasks/<id>.parent and .chain, written by nas-task) is
one card: the state of its last task, which the buttons act on, « En cours »
while it runs or has just been launched, and the time since its first task
started. The steps in between are not shown.

Also lists the scheduled tasks of every stack (schedules.json): when they run,
their next and last run, as written by the shared launcher schedules/run. A
task is paused with an empty file paused/<id>, which the launcher reads before
each run, and resumed by removing it.

/rapports shows the reports the scheduled tasks write: one JSON file per run,
<root>/<task id>/<YYYY-MM-DD>.json, in schedules/reports (scripts of the
stacks) or claude/reports (tasks done by Claude on the NAS). Their ntfy
notification stays short and opens this page.
"""
import calendar
import datetime
import json
import os
import re
import shlex
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

JOBS = Path(os.environ.get("JOBS_DIR", "/jobs"))
REQUESTS = Path(os.environ.get("REQUESTS_DIR", "/requests"))
PORT = int(os.environ.get("PORT", "8240"))
PAGES = {path: ((Path(__file__).parent / name).read_bytes(), kind) for path, name, kind in (
    ("/", "index.html", "text/html"), ("/index.html", "index.html", "text/html"),
    ("/rapports", "reports.html", "text/html"), ("/rapports/", "reports.html", "text/html"),
    ("/style.css", "style.css", "text/css"), ("/common.js", "common.js", "text/javascript"),
    ("/favicon.svg", "favicon.svg", "image/svg+xml"))}
JOB_ID = re.compile(r"^[A-Za-z0-9_.-]{1,40}$")
ACTIVE = {"queued", "pull", "build", "setup", "running"}
LOG_LINES = 40
CLAUDE = Path(os.environ.get("CLAUDE_DIR", "/claude"))
HIDDEN = Path(os.environ.get("HIDDEN_DIR", "/hidden"))  # conversations removed from the page
CONV_ID = re.compile(r"^[0-9a-f-]{36}$")
RECENT_DAYS = 7      # conversations shown
WORKING_IDLE = 900   # a turn with no write for this long is treated as stopped
ALIVE_LATE = 180     # task-runner heartbeat (every 60 s) older than this: run gone
SCHEDULES = Path(os.environ.get("SCHEDULES_DIR", "/schedules"))
REPORT_ROOTS = [SCHEDULES / "reports", CLAUDE / "reports"]
REPORT_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
REPORTS_KEPT = 30    # dates listed per task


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
    }


SIZE = re.compile(r"^([\d.]+)\s*([kmgt]?)i?b?$", re.I)


def size_bytes(text):
    """Docker sizes ("612.4MiB", "1.2GiB") in bytes."""
    m = SIZE.match((text or "").strip())
    if not m:
        return 0
    return int(float(m.group(1)) * 1024 ** " kmgt".index((m.group(2) or " ").lower()))


def host_memory():
    for line in read(Path("/proc/meminfo")).splitlines():
        if line.startswith("MemTotal:"):
            return int(line.split()[1]) * 1024
    return 0


def totals(found):
    """What all the running jobs use together, against what the NAS has."""
    running = [j["stats"] for j in found if j["active"] and j["stats"]]
    return {
        "cpus": round(sum(float(s["cpu"].rstrip("%") or 0) for s in running) / 100, 2),
        "memory": sum(size_bytes(s["memory"].split(" / ")[0]) for s in running),
        "pids": sum(int(s["pids"] or 0) for s in running),
        "hostCpus": os.cpu_count() or 0,
        "hostMemory": host_memory(),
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


def short(text, n):
    text = " ".join(str(text).split())
    return text if len(text) <= n else text[: n - 1] + "…"


def prompt_text(rec):
    """Text typed by the user, or None for tool results and injected messages."""
    if rec.get("type") != "user" or rec.get("isMeta") or rec.get("isSidechain"):
        return None
    c = rec.get("message", {}).get("content")
    if isinstance(c, str):
        text = c
    elif isinstance(c, list) and c and all(isinstance(x, dict) and x.get("type") == "text" for x in c):
        text = " ".join(x.get("text", "") for x in c)
    else:
        return None
    if text.lstrip().startswith("<"):  # command output, reminders, task notifications
        return None
    return text


def stamp(value):
    try:
        return calendar.timegm(time.strptime(value[:19], "%Y-%m-%dT%H:%M:%S"))
    except (TypeError, ValueError):
        return None


def tail_records(path, size=1 << 20):
    with path.open("rb") as f:
        f.seek(0, os.SEEK_END)
        end = f.tell()
        f.seek(max(0, end - size))
        raw = f.read().decode(errors="replace").splitlines()
    if end > size:
        raw = raw[1:]  # first line is cut
    out = []
    for line in raw:
        try:
            out.append(json.loads(line))
        except ValueError:
            continue
    return out


TURNS = {}  # id -> (bytes read, start of the last prompt): long conversations


def last_turn(path):
    """Start of the last prompt, read incrementally: in a long conversation it
    can be far before the tail that the page reads every few seconds."""
    size = path.stat().st_size
    offset, start = TURNS.get(path.stem, (0, None))
    if size < offset:  # rewritten
        offset, start = 0, None
    with path.open("rb") as f:
        f.seek(offset)
        chunk = f.read(size - offset)
    end = chunk.rfind(b"\n") + 1  # a line still being written waits
    for line in chunk[:end].splitlines():
        if b'"user"' not in line:
            continue
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        if prompt_text(rec):
            start = stamp(rec.get("timestamp")) or start
    TURNS[path.stem] = (offset + end, start)
    return start


def launch_time(tasks, sid):
    """When nas-task sent the task: .dir is written once, then only read. The
    conversation cannot tell: prompt_text skips a brief that is a /command."""
    try:
        return int((tasks / f"{sid}.dir").stat().st_mtime)
    except OSError:
        return None


def run_alive(tasks, sid, mtime):
    """A task-runner run is under way (see the module docstring)."""
    if not (tasks / f"{sid}.pid").exists() or (tasks / f"{sid}.exit").exists():
        return False
    try:
        return time.time() - (tasks / f"{sid}.alive").stat().st_mtime < ALIVE_LATE
    except OSError:
        # Runner from before the heartbeat: the transcript must move
        return time.time() - mtime < WORKING_IDLE


PARSED = {}  # path -> ((mtime, size, is a task), summary): only changed transcripts are read again
CLAUDE_LOCK = threading.Lock()  # one read of the transcripts at a time, or the memory limit is hit


def summary(path, task):
    """What the page needs from a transcript, or None if it has no prompt."""
    st = path.stat()
    key = (st.st_mtime_ns, st.st_size, task)
    known = PARSED.get(path)
    if known and known[0] == key:
        return known[1]
    found = parse(path, task)
    PARSED[path] = (key, found)
    return found


def parse(path, task):
    first = None
    with path.open("rb") as f:
        for line in f:
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            # A task always starts with its brief, which prompt_text skips when
            # it is a /command: without it, the task would be missing here
            if prompt_text(rec) or (task and rec.get("type") == "user" and not rec.get("isSidechain")):
                first = rec
                break
    if not first:
        return None
    title, turn_start, ended = None, None, False
    for r in tail_records(path):
        if r.get("type") == "custom-title":
            title = r.get("customTitle")
        if r.get("isSidechain"):
            continue
        if prompt_text(r):
            turn_start, ended = stamp(r.get("timestamp")), False
        elif r.get("type") == "assistant":
            ended = r.get("message", {}).get("stop_reason") == "end_turn"
        elif r.get("type") == "user":
            ended = False  # a tool result: the turn goes on
    return {"title": title or short(prompt_text(first) or "", 60), "cwd": first.get("cwd") or "",
            "started": stamp(first.get("timestamp")), "turnStarted": turn_start, "ended": ended}


def conversation(path, names):
    sid, tasks = path.stem, CLAUDE / "tasks"
    task = (tasks / f"{sid}.dir").exists()
    info = summary(path, task)
    if not info:
        return None
    turn_start, ended = info["turnStarted"], info["ended"]
    mtime = path.stat().st_mtime
    stopped = task and (tasks / f"{sid}.stopped").exists()
    paused = task and not stopped and (tasks / f"{sid}.paused").exists()
    if task:
        working = not stopped and not paused and run_alive(tasks, sid, mtime)
    else:
        working = not ended and time.time() - mtime < WORKING_IDLE
    failed = task and not working and not stopped and not paused and read(tasks / f"{sid}.exit", "0") not in ("", "0")
    if working and turn_start is None:
        turn_start = last_turn(path)
    requests = CLAUDE / "stop"
    return {
        "id": sid,
        "name": read(names / sid) or info["title"],
        "folder": info["cwd"].replace("/home/claude", "~"),
        "started": launch_time(tasks, sid) or info["started"],
        "turnStarted": turn_start,
        "pausedSince": paused and int((tasks / f"{sid}.paused").stat().st_mtime),
        "lastActivity": int(mtime),
        "working": working,
        "task": task,
        "stopped": stopped,
        "paused": paused,
        "failed": failed,
        "stopRequested": (working or paused) and (requests / sid).exists(),
        "pauseRequested": working and (requests / f"{sid}.pause").exists(),
        "resumeRequested": paused and (requests / f"{sid}.resume").exists(),
    }


def chain_links(tasks):
    """Task id -> (chain id, parent id) for the tasks in a chain."""
    links = {}
    for f in tasks.glob("*.chain"):
        sid = f.name[:-6]
        if CONV_ID.match(sid):
            links[sid] = (read(f), read(tasks / f"{sid}.parent"))
    return links


def launched(tasks, sid):
    """A task in a chain with no conversation yet: just started by the
    previous one, or interrupted before its first reply."""
    if (tasks / f"{sid}.stopped").exists() or (tasks / f"{sid}.paused").exists():
        return False
    if (tasks / f"{sid}.exit").exists():
        return False
    try:
        mtime = (tasks / f"{sid}.dir").stat().st_mtime
    except OSError:
        return False
    if (tasks / f"{sid}.pid").exists():
        return run_alive(tasks, sid, mtime)
    return time.time() - mtime < ALIVE_LATE  # task-runner starts it at once


def chains(convs, tasks):
    """One card per chain: its last task, with the chain's position and list."""
    links = chain_links(tasks)
    if not links:
        return convs
    by_id = {c["id"]: c for c in convs}
    parents = {p for _, p in links.values()}
    members = {}
    for sid, (key, _) in links.items():
        members.setdefault(key, {key}).add(sid)

    def depth(sid):
        n, seen = 1, set()
        while sid in links and sid not in seen:
            seen.add(sid)
            sid = links[sid][1]
            n += 1
        return n

    out, used = [], set()
    for key, ids in members.items():
        order = sorted(ids, key=lambda i: (depth(i), (by_id.get(i) or {}).get("started") or 0))
        used.update(ids)
        shown = [by_id[i] for i in order if i in by_id]
        current = order[-1]
        if current in by_id:
            card = dict(by_id[current])
        elif launched(tasks, current) and shown:
            # The next task starts: the chain still works, under its id
            card = dict(shown[-1], id=current, working=True, stopped=False, paused=False, failed=False,
                        turnStarted=None, usage=None, stopRequested=False, pauseRequested=False, resumeRequested=False)
        elif shown:
            card = dict(shown[-1])
        else:
            continue
        # From the launch of the chain, also once its first tasks are too old
        # to be shown (RECENT_DAYS)
        starts = [launch_time(tasks, i) for i in ids] + [c["started"] for c in shown]
        card["started"] = min((s for s in starts if s), default=None)
        card["chain"] = {
            "position": len(order),
            "tasks": [{"id": i, "position": n + 1, "started": launch_time(tasks, i) or (by_id.get(i) or {}).get("started"),
                       "lastActivity": (by_id.get(i) or {}).get("lastActivity"),
                       "status": status_of(by_id.get(i), tasks, i, parents)} for n, i in enumerate(order)],
        }
        out.append(card)
    return [c for c in convs if c["id"] not in used] + out


def status_of(c, tasks, sid, parents):
    """Short state of one task of a chain, for its list."""
    if c and c["working"]:
        return "en cours"
    if c and c["paused"]:
        return "en pause"
    if (tasks / f"{sid}.stopped").exists():
        return "arrêtée"
    code = read(tasks / f"{sid}.exit", None)
    if code is None:
        return "démarre" if launched(tasks, sid) else "interrompue"
    if code != "0":
        return "échec"
    return "suite lancée" if sid in parents else "terminée"


def claude():
    projects, names = CLAUDE / "projects", CLAUDE / "sessions"
    if not projects.is_dir():
        return {"available": False, "conversations": []}
    limit = time.time() - RECENT_DAYS * 86400
    convs = []
    for path in projects.glob("*/*.jsonl"):
        try:
            if path.stat().st_mtime < limit:
                continue
            c = conversation(path, names)
        except OSError:
            continue
        if c:
            convs.append(c)
    convs = [c for c in chains(convs, CLAUDE / "tasks") if not (HIDDEN / c["id"]).exists()]
    # Running and paused ones by start, so that their cards never swap under the mouse
    convs.sort(key=lambda c: (not c["working"], not c["paused"],
                              -(c["started"] or 0) if c["working"] or c["paused"] else -c["lastActivity"]))
    usage = None
    try:
        usage = json.loads(read(CLAUDE / "status" / "usage.json"))
    except ValueError:
        pass
    # Each running or paused conversation gets what its own processes use
    sessions = (usage or {}).pop("sessions", {}) if usage and time.time() - usage.get("time", 0) < 30 else {}
    for c in convs:
        c["usage"] = sessions.get(c["id"]) if c["working"] or c["paused"] else None
    return {"available": True, "conversations": convs[:30], "usage": usage}


def cron_values(field, lo, hi):
    """Values of one cron field: *, n, a-b, lists and steps."""
    out = set()
    for part in field.split(","):
        span, _, step = part.partition("/")
        if span == "*":
            a, b = lo, hi
        elif "-" in span:
            a, b = map(int, span.split("-"))
        else:
            a = int(span)
            b = hi if step else a
        out.update(range(a, b + 1, int(step or 1)))
    return out


def next_run(expr, now):
    """Next time a 5-field cron expression fires after now (local time)."""
    minute, hour, dom, month, dow = expr.split()
    mins, hours = cron_values(minute, 0, 59), cron_values(hour, 0, 23)
    days, months = cron_values(dom, 1, 31), cron_values(month, 1, 12)
    weekdays = {d % 7 for d in cron_values(dow, 0, 7)}
    t = now.replace(second=0, microsecond=0) + datetime.timedelta(minutes=1)
    end = t + datetime.timedelta(days=400)
    while t < end:
        day_ok, wday_ok = t.day in days, (t.weekday() + 1) % 7 in weekdays
        day = (day_ok or wday_ok) if dom != "*" and dow != "*" else (day_ok and wday_ok)
        if t.month not in months or not day:
            t = (t + datetime.timedelta(days=1)).replace(hour=0, minute=0)
        elif t.hour not in hours:
            t = (t + datetime.timedelta(hours=1)).replace(minute=0)
        elif t.minute not in mins:
            t += datetime.timedelta(minutes=1)
        else:
            return int(t.timestamp())
    return None


def schedules():
    try:
        listed = json.loads(read(SCHEDULES / "schedules.json", "[]"))
    except ValueError:
        return []
    now, out = datetime.datetime.now(), []
    for item in listed:
        sid = item.get("id", "")
        if not JOB_ID.match(sid):
            continue
        try:
            last = json.loads(read(SCHEDULES / "last" / f"{sid}.json", "null"))
        except ValueError:
            last = None
        running = read(SCHEDULES / "last" / f"{sid}.running").strip()
        paused = SCHEDULES / "paused" / sid
        try:
            nxt = next_run(item.get("cron", ""), now)
        except ValueError:
            nxt = None
        out.append({
            "id": sid, "name": item.get("name", sid), "description": item.get("description", ""),
            "when": item.get("when", ""), "stack": item.get("stack", ""),
            "paused": paused.exists(),
            "pausedSince": int(paused.stat().st_mtime) if paused.exists() else None,
            "running": int(running) if running.isdigit() else None,
            "last": last if isinstance(last, dict) else None,
            "next": nxt,
        })
    return out


def report_dirs():
    """Task id -> folders holding its reports."""
    found = {}
    for root in REPORT_ROOTS:
        if root.is_dir():
            for d in root.iterdir():
                if d.is_dir() and JOB_ID.match(d.name):
                    found.setdefault(d.name, []).append(d)
    return found


def reports():
    try:
        names = {s["id"]: s.get("name", s["id"]) for s in json.loads(read(SCHEDULES / "schedules.json", "[]"))}
    except (ValueError, KeyError, TypeError):
        names = {}
    out = []
    for sid, dirs in report_dirs().items():
        dates = sorted({f.stem for d in dirs for f in d.glob("*.json") if REPORT_DATE.match(f.stem)}, reverse=True)
        if dates:
            out.append({"id": sid, "name": names.get(sid, sid), "dates": dates[:REPORTS_KEPT]})
    order = list(names)
    out.sort(key=lambda r: order.index(r["id"]) if r["id"] in order else len(order))
    return out


def report(sid, date):
    if not JOB_ID.match(sid) or not REPORT_DATE.match(date):
        return None
    for d in report_dirs().get(sid, []):
        f = d / f"{date}.json"
        if f.is_file():
            try:
                return json.loads(f.read_text())
            except ValueError:
                return None
    return None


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
        if self.path in PAGES:
            self.send(200, *PAGES[self.path])
        elif self.path == "/api/jobs":
            found = jobs()
            self.send(200, {"now": int(time.time()), "jobs": found, "totals": totals(found)})
        elif self.path == "/api/claude":
            with CLAUDE_LOCK:
                found = claude()
            self.send(200, {"now": int(time.time()), **found})
        elif self.path == "/api/reports":
            self.send(200, {"reports": reports()})
        elif re.fullmatch(r"/api/reports/[^/]+/[^/]+", self.path):
            _, _, _, sid, date = self.path.split("/")
            found = report(sid, date)
            self.send(200 if found else 404, found or {"error": "rapport introuvable"})
        elif self.path == "/api/schedules":
            self.send(200, {"now": int(time.time()), "schedules": schedules()})
        elif self.path == "/api/health":
            self.send(200, {"ok": JOBS.is_dir()})
        else:
            self.send(404, {"error": "introuvable"})

    def do_POST(self):
        # Same-origin fetch only: a cross-site form cannot set this header
        if self.headers.get("X-Requested-With") != "nasrun":
            return self.send(403, {"error": "requête refusée"})
        m = re.fullmatch(r"/api/claude/([^/]+)/(stop|pause|resume)", self.path)
        if m:
            # Only the tasks sent from the Mac: app conversations are stopped in the app
            if not CONV_ID.match(m.group(1)) or not (CLAUDE / "tasks" / f"{m.group(1)}.dir").exists():
                return self.send(404, {"error": "tâche introuvable"})
            suffix = "" if m.group(2) == "stop" else f".{m.group(2)}"
            (CLAUDE / "stop" / f"{m.group(1)}{suffix}").touch()
            return self.send(202, {"ok": True})
        m = re.fullmatch(r"/api/claude/([^/]+)/(hide|show)", self.path)
        if m:
            if not CONV_ID.match(m.group(1)) or not any((CLAUDE / "projects").glob(f"*/{m.group(1)}.jsonl")):
                return self.send(404, {"error": "conversation introuvable"})
            mark = HIDDEN / m.group(1)
            if m.group(2) == "hide":
                mark.touch()
            elif mark.exists():
                mark.unlink()
            return self.send(200, {"ok": True})
        m = re.fullmatch(r"/api/schedules/([^/]+)/(pause|resume)", self.path)
        if m:
            if not JOB_ID.match(m.group(1)) or m.group(1) not in {s["id"] for s in schedules()}:
                return self.send(404, {"error": "tâche introuvable"})
            mark = SCHEDULES / "paused" / m.group(1)
            if m.group(2) == "pause":
                mark.touch()
            elif mark.exists():
                mark.unlink()
            return self.send(200, {"ok": True})
        m = re.fullmatch(r"/api/jobs/([^/]+)/stop", self.path)
        if not m or not JOB_ID.match(m.group(1)) or not (JOBS / m.group(1) / "job.env").exists():
            return self.send(404, {"error": "job introuvable"})
        (REQUESTS / f"{m.group(1)}.stop").touch()
        self.send(202, {"ok": True})

    def log_message(self, *args):
        pass


def warm_up():
    """First read of every transcript (about 30 s), before anyone opens the page."""
    with CLAUDE_LOCK:
        claude()


if __name__ == "__main__":
    threading.Thread(target=warm_up, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()

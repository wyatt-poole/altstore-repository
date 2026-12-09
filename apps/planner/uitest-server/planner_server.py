"""Planner server: Wyatt's daily planner (the "earn your free time" checklist) as a small web app + API.

UI TEST COPY (apps/planner/uitest-server): a trimmed copy of the real server used only by the
planner-uitest workflow. No scheduler, no home automation calls, no calendar or school sources.
Every route lives under /planner/<token>/; the token is read from planner_token.txt (the workflow
writes the dummy "testtoken"). Listens on 127.0.0.1:$PLANNER_PORT.

Routes (all under the prefix):
  GET  /                  the app (index.html)
  GET  /manifest.webmanifest, /icon.png
  GET  /api/state         {"version": n, "state": {...}}
  PUT  /api/state         body {"base": n, "state": {...}, "by": "app"|"claude"} -> 409 with the current copy if
                          someone else saved first. Every save keeps a backup and a line in changes.jsonl.
  GET  /api/events        Server-Sent Events: "state" (new version), "ping" every 20 s, "time" for clock sync
  GET  /api/changes?since=ISO   recent change log (Claude reads this to acknowledge edits made in the app)
  POST /api/ask           body {"text": "..."} -> saves the message; the app copies it and opens the chat (see ask_claude)
  GET  /api/time          server clock in ms (the app corrects its clock with it)
  GET  /api/screen?name=home|item|add|ask|trash&args=JSON   server-driven screen for the 2.0 app (planner_screens.py)
  GET  /api/widget        small summary for widgets, Siri and Live Activities
  GET  /api/notifications local notifications for the next 24 h
  GET  /api/leave_by      today's leave-by: first step away from the dorm minus the walk (leave_nag reads this)
  GET  /api/wake?day=     the planner's wake time for a day (the planner owns it; HA only receives it at 9:02 PM)
  POST /api/wake          body {"day": "YYYY-MM-DD", "time": "HH:MM"} sets state["wake"][day] ("" clears it)
  GET  /api/view          everything the 1.1 native app draws (times, colours, now card), computed by planner_logic.py
  POST /api/action        {"op": ...} one change from the native app (tick, delete, minutes, lock, merge, move, add,
                          reorder...), applied on the server; returns the new view

Plain stdlib, no installs. Files live next to this script in planner/.
"""
import json, os, sys, time, threading, urllib.request, shutil, datetime, importlib
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "planner")
os.makedirs(os.path.join(DATA, "backups"), exist_ok=True)
STATE = os.path.join(DATA, "state.json")          # {"version": n, "state": {...}}
CHANGES = os.path.join(DATA, "changes.jsonl")
LOG = os.path.join(HERE, "planner_server.log")
TOKEN = open(os.path.join(HERE, "planner_token.txt")).read().strip()
PREFIX = "/planner/" + TOKEN
PORT = int(os.environ.get("PLANNER_PORT", "8822"))  # 8830 is inside a Windows reserved port range on this PC
# ALT = a test copy: own state, no scheduler.
ALT = bool(os.environ.get("PLANNER_ALT"))
KEEP_BACKUPS = 300

lock = threading.RLock()  # re-entrant: an action holds it while it saves
listeners = []        # one queue (list + Condition) per open SSE connection
sys.path.insert(0, HERE)
import planner_logic as logic
import planner_screens as screens
_mtimes = {}


def _fresh(mod):
    """Reload a module when its file changes, so logic and screen fixes go live without a restart."""
    m = os.path.getmtime(mod.__file__)
    if _mtimes.get(mod.__name__) not in (None, m):
        importlib.reload(mod)
        log("reloaded " + mod.__name__)
    _mtimes[mod.__name__] = os.path.getmtime(mod.__file__)
    return mod


def L():
    return _fresh(logic)


def S():
    L()
    try:
        import planner_planday
        _fresh(planner_planday)
    except Exception as e:
        log("planday import: %r" % e)
    return _fresh(screens)


def log(msg):
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")


def load():
    try:
        with open(STATE, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {"version": 0, "state": {"groups": []}}


def summarize(old, new):
    """Short human description of what changed, so Claude can acknowledge app edits without diffing by hand."""
    def items(s):
        out = {}
        for g in s.get("groups", []):
            for i in g.get("items", []):
                out[i.get("id")] = (g.get("g"), i)
        return out
    a, b = items(old), items(new)
    notes = []
    for k in b:
        if k not in a:
            notes.append("added '%s' to %s" % (b[k][1].get("t"), b[k][0]))
        else:
            (ga, ia), (gb, ib) = a[k], b[k]
            t = ib.get("t")
            if ia.get("d") != ib.get("d"):
                notes.append(("ticked '%s'" if ib.get("d") else "unticked '%s'") % t)
            if ia.get("m") != ib.get("m"):
                notes.append("'%s' %s -> %s min" % (t, ia.get("m"), ib.get("m")))
            if ia.get("fa") != ib.get("fa") or bool(ia.get("fix")) != bool(ib.get("fix")):
                notes.append("'%s' lock/time changed" % t)
            if ga != gb:
                notes.append("moved '%s' to %s" % (t, gb))
            if ia.get("t") != ib.get("t"):
                notes.append("renamed '%s' to '%s'" % (ia.get("t"), t))
            if ia.get("w") != ib.get("w"):
                notes.append("'%s' merge changed" % t)
    for k in a:
        if k not in b:
            notes.append("deleted '%s'" % a[k][1].get("t"))
    # order changes inside a day are common after drags; mention once
    if not notes and old != new:
        notes.append("reordered or minor edit")
    return notes[:30]


def save(new_state, base, by):
    with lock:
        cur = load()
        if base is not None and base != cur["version"]:
            return False, cur
        ver = cur["version"] + 1
        doc = {"version": ver, "state": new_state, "saved": int(time.time() * 1000), "by": by}
        tmp = STATE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False)
        if os.path.exists(STATE):
            shutil.copy2(STATE, os.path.join(DATA, "backups", "state-%06d.json" % cur["version"]))
        os.replace(tmp, STATE)
        notes = summarize(cur.get("state", {}), new_state)
        with open(CHANGES, "a", encoding="utf-8") as f:
            f.write(json.dumps({"at": datetime.datetime.now().isoformat(timespec="seconds"), "v": ver, "by": by,
                                "notes": notes}, ensure_ascii=False) + "\n")
        # keep the backup folder from growing forever
        bk = sorted(os.listdir(os.path.join(DATA, "backups")))
        for old in bk[:-KEEP_BACKUPS]:
            try:
                os.remove(os.path.join(DATA, "backups", old))
            except OSError:
                pass
    broadcast("state", {"version": ver, "by": by})
    return True, doc


def broadcast(event, data):
    msg = ("event: %s\ndata: %s\n\n" % (event, json.dumps(data))).encode()
    for q in list(listeners):
        with q["cv"]:
            q["msgs"].append(msg)
            q["cv"].notify()


def ask_claude(text):
    """For now: save his message (planner/asks.jsonl, which Claude's hourly check reads) and let the app open the
    chat with the text on the clipboard. Delivering it straight into the chat needs an API token for its own
    scheduled task, which only Wyatt can create on claude.ai (open item)."""
    with open(os.path.join(DATA, "asks.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"at": datetime.datetime.now().isoformat(timespec="seconds"), "text": text}, ensure_ascii=False) + "\n")
    return "queued"


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _path(self):
        p = self.path.split("?")[0]
        if not p.startswith(PREFIX):
            return None
        rest = p[len(PREFIX):] or "/"
        return rest

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}")

    def do_GET(self):
        p = self._path()
        if p is None:
            return self._send(404, "not found", "text/plain")
        if p in ("/", "/index.html"):
            return self._send(200, open(os.path.join(HERE, "planner_app.html"), "rb").read(), "text/html; charset=utf-8")
        if p == "/manifest.webmanifest":
            return self._send(200, {"name": "Planner", "short_name": "Planner", "start_url": PREFIX + "/",
                                    "display": "standalone", "background_color": "#e7e4df", "theme_color": "#141210",
                                    "icons": [{"src": PREFIX + "/icon.png", "sizes": "512x512", "type": "image/png"}]},
                              "application/manifest+json")
        if p == "/icon.png":
            return self._send(200, open(os.path.join(HERE, "planner_icon.png"), "rb").read(), "image/png")
        if p == "/api/state":
            return self._send(200, load())
        if p == "/api/screen":
            from urllib.parse import parse_qs, urlparse
            q = parse_qs(urlparse(self.path).query)
            name = (q.get("name") or ["home"])[0]
            args = json.loads((q.get("args") or ["{}"])[0] or "{}")
            doc = load()
            return self._send(200, S().screen(name, args, doc.get("state", {"groups": []}), doc.get("version", 0), int(time.time() * 1000)))
        if p == "/api/widget":
            doc = load()
            return self._send(200, S().widget(doc.get("state", {"groups": []}), doc.get("version", 0), int(time.time() * 1000)))
        if p == "/api/notifications":
            doc = load()
            return self._send(200, S().notifications(doc.get("state", {"groups": []}), int(time.time() * 1000)))
        if p == "/api/leave_by":
            import planner_planday as P
            _fresh(P)
            doc = load()
            st = doc.get("state", {"groups": []})
            L().normalize(st)
            return self._send(200, P.leave_by(st, int(time.time() * 1000)) or {"leave_by": None})
        if p == "/api/wake":
            import planner_planday as P
            from urllib.parse import parse_qs, urlparse
            _fresh(P)
            day = (parse_qs(urlparse(self.path).query).get("day") or [None])[0]
            now = int(time.time() * 1000)
            day = day or (datetime.date.fromisoformat(L().effective_date(now)) + datetime.timedelta(days=1)).isoformat()
            st = load().get("state", {"groups": []})
            hh, mm = P.wake_time(day, st)
            return self._send(200, {"day": day, "wake": "%02d:%02d" % (hh, mm), "set": day in st.get("wake", {})})
        if p == "/api/view":
            doc = load()
            return self._send(200, L().build_view(doc.get("state", {"groups": []}), doc.get("version", 0), int(time.time() * 1000)))
        if p == "/api/time":
            return self._send(200, {"now": int(time.time() * 1000)})
        if p == "/api/changes":
            since = self.path.split("since=")[1] if "since=" in self.path else ""
            out = []
            try:
                for line in open(CHANGES, encoding="utf-8"):
                    r = json.loads(line)
                    if r["at"] > since:
                        out.append(r)
            except OSError:
                pass
            return self._send(200, out[-200:])
        if p == "/api/events":
            return self.events()
        return self._send(404, "not found", "text/plain")

    def do_PUT(self):
        p = self._path()
        if p != "/api/state":
            return self._send(404, "not found", "text/plain")
        try:
            b = self._body()
            ok, doc = save(b["state"], b.get("base"), b.get("by", "app"))
        except Exception as e:
            log("PUT failed: %r" % e)
            return self._send(400, {"error": str(e)})
        return self._send(200 if ok else 409, doc)

    def do_POST(self):
        p = self._path()
        if p == "/api/action":
            return self.action()
        if p == "/api/wake":
            try:
                b = self._body()
                day, t = b["day"], (b.get("time") or "").strip()
                datetime.date.fromisoformat(day)
                if t:
                    hh, mm = [int(x) for x in t.split(":")[:2]]
                    assert 0 <= hh < 24 and 0 <= mm < 60
                    t = "%02d:%02d" % (hh, mm)
            except Exception:
                return self._send(400, {"error": "want {day: YYYY-MM-DD, time: HH:MM}"})
            with lock:
                doc = load()
                st = doc.get("state", {"groups": []})
                w = st.setdefault("wake", {})
                if t:
                    w[day] = t
                else:
                    w.pop(day, None)
                save(st, None, "wake")
            return self._send(200, {"day": day, "wake": t or None})
        if p == "/api/snap":
            # iPad "Send to Claude" shortcut: the raw screenshot bytes land in planner/snaps/latest.png
            # (plus a timestamped copy, last 40 kept), so Claude can look when he types "."
            try:
                n = int(self.headers.get("Content-Length") or 0)
                if n <= 0 or n > 25_000_000:
                    return self._send(400, {"error": "empty or too big"})
                data = self.rfile.read(n)
                d = os.path.join(DATA, "snaps")
                os.makedirs(d, exist_ok=True)
                name = "snap-%s.png" % datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
                with open(os.path.join(d, name), "wb") as f:
                    f.write(data)
                shutil.copyfile(os.path.join(d, name), os.path.join(d, "latest.png"))
                for old in sorted(x for x in os.listdir(d) if x.startswith("snap-"))[:-40]:
                    os.remove(os.path.join(d, old))
                log("snap saved %s (%d bytes)" % (name, n))
                return self._send(200, {"ok": True, "saved": name})
            except Exception as e:
                return self._send(500, {"error": str(e)})
        if p == "/api/propose":
            # Claude's overnight check: things it isn't sure about wait here for a one-tap approve / deny / other
            try:
                b = self._body()
                with lock:
                    doc = load()
                    st = doc.get("state", {"groups": []})
                    props = st.setdefault("proposals", [])
                    pid = "p" + str(int(time.time() * 1000))
                    props.append({"id": pid, "text": (b.get("text") or "")[:300], "action": b.get("action"),
                                  "source": b.get("source", "claude")})
                    save(st, None, "claude")
                return self._send(200, {"ok": True, "id": pid})
            except Exception as e:
                return self._send(400, {"error": str(e)})
        if p != "/api/ask":
            return self._send(404, "not found", "text/plain")
        try:
            text = (self._body().get("text") or "").strip()[:4000]
            if not text:
                return self._send(400, {"error": "empty"})
            r = ask_claude(text)
            log("ask sent: " + r)
            return self._send(200, {"ok": True})
        except Exception as e:
            log("ask failed: %r" % e)
            return self._send(502, {"error": str(e)})

    def action(self):
        """One change from the native app, applied on the server (so there are no edit conflicts).
        2.0+ sends {"op", "args"} and gets {"screen", "sheet"?, "close_sheet"?, "hooks"?} back.
        1.1 sent the fields flat and gets the old view back."""
        try:
            a = self._body()
            now = int(time.time() * 1000)
            if "args" in a:
                with lock:
                    doc = load()
                    st = doc.get("state", {"groups": []})
                    changed, extra = S().action(a.get("op"), a.get("args"), st, now, ask_claude)
                    if changed:
                        ok, doc = save(st, None, "app")
                ver, st = doc.get("version", 0), doc.get("state", {"groups": []})
                now = int(time.time() * 1000)
                out = {"screen": S().screen("home", {}, st, ver, now), "hooks": extra.get("hooks", [])}
                if extra.get("close_sheet"):
                    out["close_sheet"] = True
                elif extra.get("sheet_name"):
                    name, args = extra["sheet_name"]
                    out["sheet"] = S().screen(name, args, st, ver, now)
                log("action2 %s" % a.get("op"))
                return self._send(200, out)
            with lock:
                doc = load()
                st = doc.get("state", {"groups": []})
                note = L().apply(st, a, now)
                ok, saved = save(st, None, "app")
            log("action %s -> %s" % (a.get("op"), note))
            return self._send(200, L().build_view(saved["state"], saved["version"], int(time.time() * 1000)))
        except Exception as e:
            log("action failed: %r %r" % (e, self.path))
            return self._send(400, {"error": str(e)})

    def events(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Accel-Buffering", "no")
        self.end_headers()
        q = {"msgs": [], "cv": threading.Condition()}
        listeners.append(q)
        try:
            self.wfile.write(("event: time\ndata: %d\n\n" % int(time.time() * 1000)).encode())
            self.wfile.flush()
            while True:
                with q["cv"]:
                    q["cv"].wait(timeout=20)
                    msgs, q["msgs"] = q["msgs"], []
                if not msgs:
                    msgs = [("event: ping\ndata: %d\n\n" % int(time.time() * 1000)).encode()]
                for m in msgs:
                    self.wfile.write(m)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass
        finally:
            listeners.remove(q)


def main():
    # one instance only (the watchdog may start a second copy)
    try:
        srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    except OSError as e:
        log("can't listen on %d (%r): another planner_server running, or the port is reserved; exiting" % (PORT, e))
        return
    srv.daemon_threads = True
    log("planner server listening on 127.0.0.1:%d%s" % (PORT, " (ALT test copy, scheduler off)" if ALT else ""))
    srv.serve_forever()


if __name__ == "__main__":
    main()

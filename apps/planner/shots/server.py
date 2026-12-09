"""Tiny stand-in for the planner server, for simulator screenshots in CI.

    python3 server.py <fixtures dir> [port]

GET /<set>/<scenario>/api/screen?name=<name> returns fixtures/<set>/<scenario>/<name>.json,
else fixtures/<set>/_shared/<name>.json, else home.json (scenario first, then _shared). POST api/action answers {} so taps do nothing.
Widgets, Live Activities and notifications are switched off so no permission prompt
covers the screen. Fixtures are made-up days rendered by the real planner_screens.py.
"""
import json, os, sys
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs

ROOT = os.path.abspath(sys.argv[1])
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8765


class H(BaseHTTPRequestHandler):
    def _send(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        u = urlparse(self.path)
        parts = [p for p in u.path.split("/") if p]
        if len(parts) >= 4 and parts[-2:] == ["api", "screen"]:
            folder = os.path.join(ROOT, *parts[:-2])
            name = (parse_qs(u.query).get("name") or ["home"])[0]
            path = os.path.join(folder, name + ".json")
            shared = os.path.join(os.path.dirname(folder), "_shared")
            if not os.path.exists(path):
                # a set can keep its screens once in <set>/_shared/
                path = os.path.join(shared, name + ".json")
            if not os.path.exists(path):
                path = os.path.join(folder, "home.json")
            if not os.path.exists(path):
                path = os.path.join(shared, "home.json")
            doc = json.load(open(path))
            flags = doc.setdefault("config", {}).setdefault("flags", {})
            flags.update({"widgets": False, "live_activity": False, "notifications": False, "scripts": False})
            doc["config"]["refresh_s"] = 600
            return self._send(doc)
        self._send({})

    def do_POST(self):
        self._send({})

    def log_message(self, *a):
        sys.stderr.write("%s\n" % (a[1] if len(a) > 1 else a))


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()

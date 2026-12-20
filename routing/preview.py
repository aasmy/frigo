"""Opt-in local classifier. Accept only the current question from the private web build."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import sys

from routing.intent import IntentRouter, normalize, signals
from routing.chef import Chef, Eligibility, candidate

ORIGIN = "http://127.0.0.1:8481"


def can_select(question, labels):
    if labels in ({"recipe"}, {"cook"}, {"other"}):
        return True
    # A false extra cooking or nutrient label must not hide a plain dish
    # request. Every word has to be accounted for by the closed catalog.
    # Health, shopping, vision and explicit nutrition always keep priority.
    return ("recipe" in labels and labels <= {"recipe", "nutrition", "cook"}
            and not signals["nutrition"].search(normalize(question))
            and candidate(question) is not None)


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(5)

    def log_message(self, *args):
        pass

    def respond(self, status, routes=None, dish=None):
        data = {"intents": sorted(routes)} if routes else {}
        if dish is not None:
            data["dish"] = dish
        body = json.dumps(data).encode() if data else b""
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if self.headers.get("Origin") == ORIGIN:
            self.send_header("Access-Control-Allow-Origin", ORIGIN)
            self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Frigo-Install")
            self.send_header("Access-Control-Allow-Methods", "POST")
        self.end_headers()
        self.wfile.write(body)

    def permitted(self):
        return (self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}"
                and self.headers.get("Origin") == ORIGIN and self.path == "/intent")

    def do_OPTIONS(self):
        self.respond(204 if self.permitted() else 403)

    def do_POST(self):
        if "Transfer-Encoding" in self.headers:
            return self.respond(400)
        try:
            size = int(self.headers["Content-Length"])
            if not 0 < size <= 8192:
                return self.respond(413)
            # Drain bounded bodies before closing a rejected loopback request.
            body = self.rfile.read(size)
            if not self.permitted() or self.headers.get("X-Frigo-Install") != "preview":
                return self.respond(403)
            if self.headers.get_content_type() != "application/json":
                return self.respond(400)
            payload = json.loads(body.decode("utf8"))
            if not isinstance(payload, dict) or set(payload) != {"question"}:
                return self.respond(400)
            q = payload["question"]
            if not isinstance(q, str) or not q.strip() or len(q) > 1500:
                return self.respond(400)
        except (TypeError, ValueError, RecursionError, TimeoutError):
            return self.respond(400)
        try:
            labels = self.server.router.route(q)
            dish = None
            chef = getattr(self.server, "chef", None)
            if chef and can_select(q, labels):
                dish = chef.select(q)
                if dish:
                    labels = {"recipe"}
        except Exception:
            return self.respond(503)
        self.respond(200, labels, dish)


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    engine = IntentRouter(directory / "base", directory / "second-head.npz")
    with HTTPServer(("127.0.0.1", 8484), Handler) as server:
        server.router = engine
        mode = sys.argv[2:]
        if mode in (["--chef"], ["--chef-filter-trial"]):
            veto = Eligibility(directory / "eligibility.npz") if mode == ["--chef-filter-trial"] else None
            server.chef = Chef(engine.encode, directory / "chef.npz", veto)
        print("ready", flush=True)
        server.serve_forever()

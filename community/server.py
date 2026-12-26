#!/usr/bin/env python3
"""Run a local ScreenFit catalog, or review its submissions from a terminal."""
import argparse
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sqlite3
from threading import Lock
import time
from urllib.parse import urlsplit

from registry import ROOT, Registry, require, unpack

SITE = ROOT / "website"
TYPES = {".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
         ".css": "text/css; charset=utf-8", ".png": "image/png", ".svg": "image/svg+xml", ".avif": "image/avif"}
ENDPOINTS = {"/api/v1/submissions": "submit", "/api/v1/feedback": "feedback", "/api/v1/withdraw": "withdraw"}


class CatalogServer(ThreadingHTTPServer):
    def __init__(self, port, registry, consent=False):
        self.registry = registry
        self.intake = consent
        self.lock = Lock()
        self.hits = []
        super().__init__(("127.0.0.1", port), CatalogHandler)

    def allow_write(self):
        with self.lock:
            now = time.monotonic()
            self.hits = [hit for hit in self.hits if now - hit < 60]
            if len(self.hits) >= 30:
                return False
            self.hits.append(now)
            return True


class CatalogHandler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(8)

    def log_message(self, *args):
        pass  # No request logs, query strings or client addresses.

    def send_body(self, data, mime="application/json; charset=utf-8", status=200):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def respond(self, value, status=200):
        self.send_body(json.dumps(value, separators=(",", ":")).encode("utf-8"), status=status)

    def host_allowed(self):
        return self.headers.get("Host") in (
            f"127.0.0.1:{self.server.server_port}", f"localhost:{self.server.server_port}")

    def do_GET(self):
        if not self.host_allowed():
            return self.respond({"error": "host"}, 403)
        path = urlsplit(self.path).path
        if path == "/api/v1/profiles":
            return self.respond({"version": 1, "submissions": self.server.intake,
                                 "items": self.server.registry.published()})
        if path in ("/", "/library/"):
            path += "index.html"
        file = (SITE / path.lstrip("/")).resolve()
        if SITE not in file.parents or file.suffix not in TYPES or not file.is_file():
            return self.respond({"error": "missing"}, 404)
        data = file.read_bytes()
        if file == SITE / "library/index.html":
            # Static copies, including sites hosted under a subpath, make no API requests.
            data = data.replace(b'name="screenfit-api" content="off"', b'name="screenfit-api" content="v1"')
        self.send_body(data, TYPES[file.suffix])

    def do_POST(self):
        if self.path not in ENDPOINTS:
            return self.respond({"error": "missing"}, 404)
        if not self.host_allowed() or self.headers.get("Origin") != "http://" + self.headers["Host"]:
            return self.respond({"error": "origin"}, 403)
        if self.path != "/api/v1/withdraw" and not self.server.intake:
            return self.respond({"error": "closed"}, 403)
        if self.headers.get_content_type() != "application/json" or self.headers.get("Transfer-Encoding"):
            return self.respond({"error": "format"}, 415)
        if not self.server.allow_write():
            return self.respond({"error": "slowDown"}, 429)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            require(0 < length <= 4096)
            data = self.rfile.read(length)
            require(len(data) == length)
            action = getattr(self.server.registry, ENDPOINTS[self.path])
            result = action(unpack(data))
        except ValueError:
            return self.respond({"error": "invalid"}, 400)
        except (sqlite3.Error, OSError):
            return self.respond({"error": "unavailable"}, 503)
        self.respond(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, default=ROOT / "community" / "data" / "review.sqlite3")
    commands = parser.add_subparsers(dest="command", required=True)
    serve = commands.add_parser("serve", help="listen on loopback only")
    serve.add_argument("--port", type=int, default=8836)
    serve.add_argument("--accept-submissions", action="store_true", help="open the local review queue")
    commands.add_parser("pending")
    commands.add_parser("list")
    for verb in ["approve", "remove"]:
        commands.add_parser(verb).add_argument("id", type=int)
    args = parser.parse_args()
    registry = Registry(args.db)
    if args.command == "serve":
        with CatalogServer(args.port, registry, args.accept_submissions) as local:
            print(f"http://127.0.0.1:{local.server_port}/library/", flush=True)
            try:
                local.serve_forever()
            except KeyboardInterrupt:
                pass
    elif args.command in ("pending", "list"):
        print(json.dumps(registry.entries(pending=args.command == "pending"), indent=2))
    else:
        try:
            registry.moderate(args.id, approve=args.command == "approve")
        except ValueError as error:
            parser.error(str(error))


if __name__ == "__main__":
    main()

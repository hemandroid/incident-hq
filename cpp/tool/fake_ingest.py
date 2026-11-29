#!/usr/bin/env python3
"""Loopback fake of POST /minidump and POST /ingest, for checking native clients (stdlib only)."""
import argparse
import hmac
import json
import os
import secrets
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BODY = 10 * 1024 * 1024  # Same cap as the real route.


class TooLarge(Exception):
    pass


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    out = ""
    token = ""
    lock = threading.Lock()

    def log_message(self, *_):
        pass

    def reply(self, status, body=b"", content_type="text/plain"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        if status >= 400:
            # The body may be unread, so the connection cannot be reused.
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        self.wfile.write(body)

    def do_HEAD(self):
        # Only POST /ingest and POST /minidump exist; HEAD gets 404 with headers only.
        self.send_response(404)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def read_body(self):
        # Crashpad uploads are chunked, with no Content-Length.
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            data = b""
            while True:
                size = int(self.rfile.readline(1024).split(b";")[0].strip(), 16)
                if size == 0:
                    while self.rfile.readline(1024).strip():  # Trailers.
                        pass
                    return data
                if len(data) + size > MAX_BODY:
                    raise TooLarge
                data += self.rfile.read(size)
                self.rfile.readline(1024)  # CRLF after the chunk.
        length = int(self.headers.get("Content-Length", "0"))
        if length > MAX_BODY:
            raise TooLarge
        return self.rfile.read(length)

    def do_POST(self):
        expected = "Bearer " + self.token
        given = self.headers.get("Authorization", "")
        if not hmac.compare_digest(given.encode(), expected.encode()):
            return self.reply(401)
        if self.command != "POST" or self.path not in ("/minidump", "/ingest"):
            return self.reply(404)
        try:
            body = self.read_body()
        except TooLarge:
            return self.reply(413)
        except ValueError:
            return self.reply(400)
        if self.path == "/minidump":
            return self.minidump(body)
        self.ingest(body)

    # Any other method gets the same auth check, then 404 (stdlib would answer 501).
    # HEAD stays unhandled: reply() writes a body, which a HEAD response must not carry.
    do_PUT = do_DELETE = do_PATCH = do_OPTIONS = do_GET = do_POST

    def minidump(self, body):
        if self.headers.get("Content-Type") != "application/octet-stream" or body[:4] != b"MDMP":
            return self.reply(400)
        dump_id = secrets.token_hex(16)
        fd = os.open(os.path.join(self.out, dump_id + ".dmp"), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(body)
        self.reply(200, json.dumps({"minidump": dump_id}).encode(), "application/json")

    def ingest(self, body):
        try:
            entries = json.loads(body)
        except ValueError:
            return self.reply(400)
        if not isinstance(entries, list):
            return self.reply(400)
        with self.lock, open(os.path.join(self.out, "incidents.jsonl"), "a") as f:
            for entry in entries:
                f.write(json.dumps(entry) + "\n")
        self.reply(200, ("accepted %d" % len(entries)).encode())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--token", default="fake-token")
    args = parser.parse_args()
    Handler.out, Handler.token = args.out, args.token
    ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()

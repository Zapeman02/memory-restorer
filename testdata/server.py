"""A pretend Snapchat page with the ZIPs in a folder. The first download of each is cut halfway,
and one link never works. Every visit gives new links, which only work for the first ZIP they are used for.
On /slow every download takes so long that iOS stops the app meanwhile."""

import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ZIPS = {path.name: path.read_bytes() for path in sorted(Path(sys.argv[1]).glob("*.zip"))}
# Named like the others, but the link no longer works.
OLD = next(iter(ZIPS)).split("~")[0] + "~1700000000000-99.zip"
cut = set()
visits = 0
used = {}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        global visits
        name, _, key = self.path[1:].partition("?key=")
        if name in ("", "slow"):
            visits += 1
            links = "".join(f'<p style="font-size:30px">{zip}<br><button style="font-size:40px" '
                            f'''onclick="location='/{zip}?key={visits}{name}'">Download</button></p>''' for zip in [*ZIPS, OLD])
            return self.answer(200, links.encode(), {"Content-Type": "text/html", "Set-Cookie": "login=yes; Path=/"})
        if name not in ZIPS or used.setdefault(key, name) != name or "login=yes" not in self.headers.get("Cookie", ""):
            return self.answer(403, b"<title>403 Forbidden</title>", {"Content-Type": "text/html"})
        if key.endswith("slow"):
            time.sleep(20)
        data = ZIPS[name]
        start = int(self.headers.get("Range", "bytes=0-")[6:].split("-")[0])
        headers = {"Content-Type": "application/zip", "Accept-Ranges": "bytes", "ETag": '"1"'}
        if start:
            headers["Content-Range"] = f"bytes {start}-{len(data) - 1}/{len(data)}"
        elif name not in cut:
            cut.add(name)
            self.head(200, len(data), headers)
            self.wfile.write(data[: len(data) // 2])
            self.close_connection = True
            return self.connection.shutdown(socket.SHUT_RDWR)
        self.answer(206 if start else 200, data[start:], headers)

    def head(self, status, length, headers):
        self.send_response(status)
        for name, value in {**headers, "Content-Length": length}.items():
            self.send_header(name, str(value))
        self.end_headers()

    def answer(self, status, body, headers):
        self.head(status, len(body), headers)
        self.wfile.write(body)

    def log_message(self, *arguments):
        pass


ThreadingHTTPServer(("127.0.0.1", 8765), Handler).serve_forever()

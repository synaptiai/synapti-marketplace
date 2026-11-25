"""A private git origin over HTTP for the engine's fetch tests (plan 1c, B4).

serve(git, root, user, password) starts a threaded HTTP server on
127.0.0.1 at a port the system picks, in the calling process, and returns
(server, log). Every request without `Authorization: Basic <user:password>`
gets 401 with a Basic challenge, so git asks its credential helpers, as it
does for a private https origin; a request with it is answered by
`git http-backend` (git's own smart-HTTP CGI program) over the bare
repositories under root. log is a list of (method, path, auth), auth being
"none", "good" or "bad". server.shutdown() stops it.

Plain HTTP, not https: git asks its credential helpers the same way for
both, and no certificate is needed offline.
"""

import base64
import http.server
import os
import subprocess
import threading


def serve(git, root, user="x", password="p"):
    want = "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()
    log = []

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.0"

        def log_message(self, *args):
            pass

        def _answer(self):
            auth = self.headers.get("Authorization")
            path, _, query = self.path.partition("?")
            log.append((self.command, path, "none" if auth is None else "good" if auth == want else "bad"))
            if auth != want:
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Basic realm="flow-e2e"')
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
            env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": os.environ.get("HOME", "/"),
                   "GIT_CONFIG_NOSYSTEM": "1", "GIT_PROJECT_ROOT": root, "GIT_HTTP_EXPORT_ALL": "1",
                   "REQUEST_METHOD": self.command, "PATH_INFO": path, "QUERY_STRING": query,
                   "CONTENT_TYPE": self.headers.get("Content-Type", ""), "CONTENT_LENGTH": str(len(body)),
                   "REMOTE_USER": user, "REMOTE_ADDR": "127.0.0.1"}
            if self.headers.get("Content-Encoding"):
                env["HTTP_CONTENT_ENCODING"] = self.headers["Content-Encoding"]
            if self.headers.get("Git-Protocol"):
                env["GIT_PROTOCOL"] = self.headers["Git-Protocol"]
            p = subprocess.run([git, "http-backend"], input=body, capture_output=True, env=env, timeout=60)
            head, sep, rest = p.stdout.partition(b"\r\n\r\n")
            if not sep:
                head, sep, rest = p.stdout.partition(b"\n\n")
            status, headers = 200, []
            for line in head.decode("latin-1").splitlines():
                name, _, value = line.partition(":")
                if name.lower() == "status":
                    status = int(value.strip().split(" ")[0])
                elif name:
                    headers.append((name, value.strip()))
            self.send_response(status)
            for name, value in headers:
                if name.lower() != "content-length":
                    self.send_header(name, value)
            self.send_header("Content-Length", str(len(rest)))
            self.end_headers()
            self.wfile.write(rest)

        do_GET = _answer
        do_POST = _answer

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, log

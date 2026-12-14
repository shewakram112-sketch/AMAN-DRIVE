"""Serve the private Admin web build and forward its API calls to Render."""

import argparse
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
from time import monotonic
from uuid import uuid4
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


RENDER_API = "https://aman-drive-uiek.onrender.com"
API_PREFIX = "/_admin_api"
DRIVER = r"/admin/drivers/[0-9]+"
PRICING = r"/admin/pricing"
FARE_RULE = rf"{PRICING}/fare-rules/[a-z_]+/[a-z_]+"
RETURN_RULE = rf"{PRICING}/return-rules/[a-z_]+"
ROUTES = {
    "GET": re.compile("|".join([
        r"/health",
        r"/admin/drivers/applications",
        rf"{DRIVER}/(?:application|documents(?:/[a-z][a-z0-9_]{{0,63}})?)",
        r"/auth/admin/account-deletion-requests",
        FARE_RULE,
        RETURN_RULE,
        rf"{PRICING}/(?:daily-driver-report|overdue-driver-commission)",
        rf"{PRICING}/drivers/[0-9]+/unpaid-commission",
    ])),
    "POST": re.compile("|".join([
        r"/admin/auth/(?:login|logout)",
        r"/auth/admin/drivers/[0-9]+/review",
        r"/auth/admin/account-deletion-requests/[0-9]+/complete",
        FARE_RULE,
        RETURN_RULE,
        rf"{PRICING}/drivers/[0-9]+/commission/[0-9]+/record-payment",
    ])),
}
MAX_BODY = 64 * 1024
MAX_RESPONSE = 10 * 1024 * 1024


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class PreviewHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def log_message(self, format, *args):
        # Avoid recording admin requests, headers, or credentials.
        pass

    def list_directory(self, path):
        self.send_error(404)
        return None

    def do_GET(self):
        if self.path.startswith(API_PREFIX + "/"):
            self.forward_api()
        else:
            super().do_GET()

    def do_POST(self):
        self.forward_api()

    def forward_api(self):
        target = urlsplit(self.path)
        path = target.path.removeprefix(API_PREFIX)
        if (
            target.netloc or not target.path.startswith(API_PREFIX + "/")
            or ROUTES[self.command].fullmatch(path) is None
        ):
            self.send_error(404)
            return

        origin = self.headers.get("Origin")
        if (
            self.headers.get("Sec-Fetch-Site") == "cross-site"
            or (origin is not None and origin != self.server.preview_origin)
            or (self.command == "POST" and origin != self.server.preview_origin)
        ):
            self.send_error(403)
            return

        trace_id = (
            uuid4().hex[:12]
            if self.server.trace_login and path == "/admin/auth/login"
            else None
        )
        started = monotonic()

        def trace(event, status=None, render_id=None):
            if trace_id is None:
                return
            line = f"admin-login {trace_id} {event} elapsed={monotonic() - started:.3f}s"
            if status is not None:
                line += f" status={status}"
            if render_id and re.fullmatch(r"[a-zA-Z0-9-]{1,80}", render_id):
                line += f" render_id={render_id}"
            print(line, flush=True)

        trace("reading-upload")
        body = None
        if self.command == "POST":
            length = self.headers.get("Content-Length", "0")
            if not length.isdecimal() or len(length) > 8 or int(length) > MAX_BODY:
                self.send_error(413)
                return
            body = self.rfile.read(int(length))
            if len(body) != int(length):
                trace("incomplete-upload")
                self.send_error(400, "Incomplete request body")
                return

        # Forward just the application headers to the fixed HTTPS backend.
        # The preview gateway's cookies and the browser's Origin stay here.
        headers = {
            name: self.headers[name]
            for name in ("Authorization", "Content-Type")
            if name in self.headers
        }
        url = RENDER_API + path
        if target.query:
            url += "?" + target.query
        request = Request(url, data=body, headers=headers, method=self.command)
        trace("waiting-for-render")
        try:
            try:
                response = build_opener(NoRedirect()).open(request, timeout=75 if path == "/health" else 45)
            except HTTPError as error:
                response = error
            with response:
                trace("render-headers", response.status, response.headers.get("rndr-id"))
                if 300 <= response.status < 400:
                    self.send_error(502, "Unexpected upstream redirect")
                    return
                data = response.read(MAX_RESPONSE + 1)
                trace("render-body-complete", response.status)
                if len(data) > MAX_RESPONSE:
                    self.send_error(502, "Upstream response too large")
                    return
                self.send_response(response.status)
                for name in ("Content-Type", "Content-Disposition"):
                    if name in response.headers:
                        self.send_header(name, response.headers[name])
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                trace("response-sent", response.status)
        except (BrokenPipeError, ConnectionResetError):
            trace("connection-closed")
        except (URLError, TimeoutError):
            trace("render-transport-error")
            self.send_error(502, "Render API unavailable")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--origin", required=True, help="Exact private HTTPS preview origin")
    parser.add_argument("--port", type=int, default=3000)
    parser.add_argument("--trace-login", action="store_true", help="Log only timing, response status, and request IDs")
    args = parser.parse_args()
    origin = urlsplit(args.origin)
    if (
        origin.scheme != "https" or not origin.hostname
        or args.origin != f"https://{origin.netloc}"
        or origin.username is not None or "*" in origin.netloc
    ):
        parser.error("--origin must be an exact HTTPS origin without a trailing slash")
    web = Path(__file__).resolve().parents[1] / "build" / "web"
    if not (web / "index.html").is_file():
        parser.error("build the Admin Flutter web app first")

    def handler(*connection):
        return PreviewHandler(*connection, directory=web)

    with ThreadingHTTPServer(("0.0.0.0", args.port), handler) as server:
        server.preview_origin = args.origin
        server.trace_login = args.trace_login
        server.serve_forever()


if __name__ == "__main__":
    main()

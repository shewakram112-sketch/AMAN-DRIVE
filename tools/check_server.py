"""Read-only comparison of the mobile routes and a server's published API."""
import json
import sys
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from main import app


def operations(spec):
    methods = {"get", "post", "put", "patch", "delete"}
    return {(method.upper(), path) for path, route in spec["paths"].items()
            if path.startswith(("/auth/", "/rides/", "/admin/"))
            for method in route if method in methods}


def check(base):
    url = urlsplit(base)
    if url.scheme != "https" or not url.hostname or url.username is not None or url.query or url.fragment:
        raise ValueError("Expected an HTTPS server URL without credentials")

    def read(path):
        with urlopen(base.rstrip("/") + path, timeout=60) as response:
            if response.url != base.rstrip("/") + path:
                raise ValueError("Unexpected redirect")
            return json.load(response)

    health = read("/health")
    if health.get("status") != "ok" or health.get("database") != "connected":
        raise SystemExit("Database health check failed")
    missing = operations(app.openapi()) - operations(read("/openapi.json"))
    for method, path in sorted(missing):
        print(method, path)
    if missing:
        raise SystemExit(f"Missing server operations: {len(missing)}")
    print("Server reports database connectivity and all mobile routes")


if __name__ == "__main__":
    check(sys.argv[1])

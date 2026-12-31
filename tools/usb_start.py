"""Start a local disposable Aman Drive phone session on Windows, macOS or Linux."""
from pathlib import Path
import os
import shutil
import socket
import subprocess
import sys
import venv

ROOT = Path(__file__).resolve().parents[1]
PORT = 18765


def attach():
    adb = shutil.which("adb")
    if not adb:
        print("Android platform-tools not found. Add adb to PATH and retry.")
        return False
    devices = subprocess.check_output([adb, "devices"], text=True).splitlines()[1:]
    attached = False
    for row in devices:
        fields = row.split()
        if len(fields) != 2 or fields[1] != "device":
            continue
        serial = fields[0]
        if ":" in serial:
            continue
        port = f"tcp:{PORT}"
        subprocess.run([adb, "-s", serial, "reverse", port, port], check=True)
        attached = True
    if not attached:
        print("No authorized USB phone. Connect and unlock a test phone, then accept USB debugging.")
    return attached


def start():
    if "--connect" in sys.argv:
        return 0 if attach() else 1
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", PORT))
    subprocess.run(["docker", "info"], stdout=subprocess.DEVNULL, check=True)
    if not attach():
        return 1
    target = ROOT / ".usb-venv"
    python = target / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    if not python.exists():
        venv.create(target, with_pip=True)
    subprocess.run([python, "-m", "pip", "install", "-r", ROOT/"backend"/"requirements.txt"], check=True)
    try:
        return subprocess.call([python, "-B", ROOT/"tools"/"usb_server.py"])
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    sys.exit(start())

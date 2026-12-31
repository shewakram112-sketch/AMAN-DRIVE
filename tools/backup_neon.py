"""Create and verify an encrypted, read-only dump outside the checkout."""
from datetime import datetime, timezone
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit, unquote

ROOT = Path(__file__).resolve().parents[1]
REQUIRED = {"users", "user_roles", "driver_profiles", "driver_applications",
            "rides", "driver_commission_ledger", "auth_sessions"}


def connection(uri):
    parsed = urlsplit(uri)
    host = parsed.hostname or ""
    name = unquote(parsed.path.lstrip("/"))
    if (parsed.scheme not in ("postgres", "postgresql") or
            not host.endswith(".neon.tech") or not host.startswith("ep-") or
            "-pooler." in host or parsed.port not in (None, 5432) or
            not parsed.username or not parsed.password or not name or
            not all(c.isalnum() or c in "_-" for c in name)):
        raise ValueError("A direct Neon connection to a named database is required")
    return dict(PGHOST=host, PGPORT="5432", PGDATABASE=name, PGUSER=unquote(parsed.username),
                PGPASSWORD=unquote(parsed.password), PGSSLMODE="verify-full",
                PGSSLROOTCERT="system", PGCONNECT_TIMEOUT="15",
                PGOPTIONS="-c default_transaction_read_only=on")


def verify_catalog(catalog):
    found = set()
    for line in catalog.splitlines():
        cols = line.split()
        if len(cols) >= 7 and cols[3:6] == ["TABLE","DATA","public"]:
            found.add(cols[6])
    if not REQUIRED <= found:
        raise RuntimeError("Required Aman Drive tables missing in backup")


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def create(directory):
    directory = directory.resolve()
    if directory.is_relative_to(ROOT):
        raise ValueError("Choose a private location outside Git")
    db = connection(os.environ["NEON_DATABASE_URL"])
    password = os.environ["AMAN_BACKUP_PASSWORD"]
    if len(password) < 24 or any(c in password for c in "\r\n"):
        raise ValueError("Use a separate backup password of at least 24 characters")
    clean = {"PATH":os.environ["PATH"], "HOME":os.environ["HOME"], "LC_ALL":"C"}
    for name in ("pg_dump","pg_restore","gpg"):
        if not shutil.which(name):
            raise RuntimeError("Install PostgreSQL 17+ client tools and GnuPG")
    os.umask(0o077)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if directory.stat().st_mode & 0o077 or directory.stat().st_uid != os.getuid():
        raise PermissionError("Backup directory must be private and owned by this user")
    with tempfile.TemporaryDirectory(dir=directory) as folder:
        temp = Path(folder)
        plain = temp/"archive.dump"
        subprocess.run(["pg_dump","--no-password","--format=custom","--lock-wait-timeout=10s",
                        "--file",str(plain)], env={**clean,**db}, check=True)
        catalog = subprocess.check_output(["pg_restore","--list",plain],env=clean,text=True)
        verify_catalog(catalog)
        # Decode all data blocks to a file sink, without creating a restore database.
        subprocess.run(["pg_restore","--file",os.devnull,plain],env=clean,check=True)
        original = digest(plain)
        encrypted = temp/"backup.gpg"
        gpg = ["gpg","--homedir",folder,"--batch","--pinentry-mode","loopback",
               "--no-symkey-cache","--passphrase-fd","0"]
        def crypt(args):
            subprocess.run(gpg+args,input=(password+"\n").encode(),env=clean,check=True)
        crypt(["--cipher-algo","AES256","--output",encrypted,"--symmetric",plain])
        plain.unlink()
        crypt(["--output",plain,"--decrypt",encrypted])
        if digest(plain) != original:
            raise RuntimeError("Backup verification failed")
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        target = directory/f"aman-{stamp}.dump.gpg"
        os.link(encrypted, target)
        target.with_suffix(".gpg.sha256").write_text(f"{digest(target)}  {target.name}\n")
        print("Verified encrypted archive:", target.name)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Provide a private output directory outside this repository")
    if not os.getenv("NEON_DATABASE_URL") or not os.getenv("AMAN_BACKUP_PASSWORD"):
        sys.exit("Missing NEON_DATABASE_URL or AMAN_BACKUP_PASSWORD")
    create(Path(sys.argv[1]))

"""Disposable phone lab. Only use synthetic identities and documents."""
import math
import os
from pathlib import Path
import secrets
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1] / "backend"
sys.path.insert(0, str(ROOT))


def docker(*args, **kwargs):
    return subprocess.check_output(["docker", *args], text=True, **kwargs).strip()


def run():
    # Never inherit a production DSN, text provider key, router or admin session.
    for name in list(os.environ):
        if name.startswith(("PG", "POSTGRES_", "SPEXT_", "DEV_", "AUTH_", "ROUTING_", "DATABASE_", "ADMIN_")):
            del os.environ[name]
    os.environ.update(POSTGRES_HOST="127.0.0.1", POSTGRES_DB="aman_usb",
                      POSTGRES_USER="lab", POSTGRES_PASSWORD=secrets.token_hex(32),
                      AUTH_MODE="spext", AUTH_SECRET=secrets.token_hex(32),
                      SPEXT_API_KEY="local-only")
    import admin_auth
    import auth
    import main
    import rides
    import uvicorn

    def local_message(phone, code, *_):
        print(f"OTP {phone} {code}", flush=True)

    def approximate(a, b):
        # Only in this lab. No GPS coordinates are sent to an outside router.
        lat1, lat2 = map(math.radians, (a.latitude, b.latitude))
        h = (math.sin((lat2 - lat1) / 2)**2 + math.cos(lat1)*math.cos(lat2)
             * math.sin(math.radians(b.longitude - a.longitude) / 2)**2)
        metres = 12742000 * math.asin(math.sqrt(min(1, h)))
        return round(metres), round(metres / 10)

    auth.send_spext_otp = local_message
    rides._road_leg = approximate
    cid = docker("run", "--rm", "-d", "-e", "POSTGRES_PASSWORD", "-e", "POSTGRES_USER",
                 "-e", "POSTGRES_DB", "-p", "127.0.0.1::5432", "postgres:16")
    try:
        host, port = docker("port", cid, "5432/tcp").split(":")
        if host != "127.0.0.1" or not port.isdecimal():
            raise RuntimeError("Database must be on loopback")
        os.environ["POSTGRES_PORT"] = port
        for _ in range(60):
            try:
                docker("exec", cid, "pg_isready", "-h", "127.0.0.1", "-U", "lab", "-d", "aman_usb")
                break
            except subprocess.CalledProcessError:
                time.sleep(1)
        else:
            raise RuntimeError("Database startup failed")
        sql = "\n".join(p.read_text(encoding="utf8") for p in sorted((ROOT/"migrations").glob("*.sql")))
        docker("exec", "-i", cid, "psql", "-q", "-v", "ON_ERROR_STOP=1", "-U", "lab",
               "-d", "aman_usb", input=sql, encoding="utf8")
        password, salt = secrets.token_urlsafe(22), secrets.token_bytes(16)
        with auth.connect_db() as db:
            if db.execute("SELECT current_database(), current_user").fetchone() != ("aman_usb", "lab"):
                raise RuntimeError("Unexpected database")
            uid = db.execute("INSERT INTO users(phone) VALUES ('+923000000099') RETURNING id").fetchone()[0]
            db.execute("""INSERT INTO admin_credentials
                (user_id,email,salt,password_hash,can_review_drivers,can_manage_pricing)
                VALUES (%s,'admin@example.invalid',%s,%s,true,true)""",
                (uid, salt, admin_auth._password_hash(password, salt)))
            rule = db.execute("""INSERT INTO fare_rules
                (booking_mode,vehicle_type,base_paisa,per_kilometer_paisa,minimum_paisa,effective_from,waiting_paisa_per_minute)
                VALUES ('local_city','bike',15000,2000,16000,now(),500) RETURNING id""").fetchone()[0]
            db.execute("INSERT INTO driver_cost_rules VALUES (%s,2,26000,100,50,50,18000,0,0)", (rule,))
        print("USB lab only. Synthetic data only. Straight-line distances. No SMS.", flush=True)
        print("ADMIN admin@example.invalid", password, flush=True)
        uvicorn.run(main.app, host="127.0.0.1", port=18765, access_log=False, proxy_headers=False)
    finally:
        docker("stop", cid)


if __name__ == "__main__":
    run()

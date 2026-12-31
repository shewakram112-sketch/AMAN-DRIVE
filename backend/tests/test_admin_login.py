"""Run from backend with unittest discovery and PostgreSQL tools on PATH."""
import os
import secrets
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import psycopg
from fastapi import HTTPException, Response
from fastapi.security import HTTPAuthorizationCredentials

import admin_auth
import auth


class AdminLoginTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if os.environ.get("AMAN_TEST_ADMIN_DB") == "isolated":
            def connect():
                return psycopg.connect(host="127.0.0.1", dbname="admin_test", user="postgres",
                                       port=55432, password=os.environ["POSTGRES_PASSWORD"])
        else:
            temp = tempfile.TemporaryDirectory()
            cls.addClassCleanup(temp.cleanup)
            data = temp.name
            subprocess.run(["initdb", "-D", data, "-U", "tester", "-A", "trust",
                            "--locale=C", "-E", "UTF8"], check=True, stdout=subprocess.DEVNULL)
            ctl = ["pg_ctl", "-D", data, "-w"]
            subprocess.run(ctl + ["-l", data + "/server.log", "-o",
                                  f"-k {data} -h ''", "start"], check=True)
            cls.addClassCleanup(subprocess.run, ctl + ["stop"], check=True)

            def connect():
                return psycopg.connect(host=data, dbname="postgres", user="tester", port=5432)

        for module in (admin_auth, auth):
            cls.enterClassContext(patch.object(module, "connect_db", connect))
        with connect() as db:
            for number in ("001", "024", "025"):
                db.execute(next(Path("migrations").glob(number + "_*.sql")).read_text())
            db.execute("INSERT INTO users (phone) VALUES ('+923000000000')")
            db.execute("INSERT INTO user_roles VALUES (1,'driver'), (1,'customer')")

    def setUp(self):
        self.body = dict(email="admin@example.invalid", password=secrets.token_urlsafe(24))
        with patch("sys.argv", ["admin_auth", "1", self.body["email"], "--review-drivers"]), \
             patch("sys.stdin.isatty", return_value=True), \
             patch("sys.stdout.isatty", return_value=True), \
             patch("getpass.getpass", side_effect=[self.body["password"]] * 2):
            admin_auth.provision()

    def login(self):
        result = admin_auth.login(Response(), self.body)
        return HTTPAuthorizationCredentials(scheme="Bearer", credentials=result["access_token"])

    def test_roles_and_logout(self):
        token = self.login()
        admin = auth.current_admin(token)
        self.assertEqual(admin["user_id"], 1)
        self.assertTrue(admin["can_review_drivers"])
        self.assertFalse(admin["can_manage_pricing"])
        with auth.connect_db() as db:
            self.assertEqual(db.execute("SELECT id FROM users").fetchall(), [(1,)])
            self.assertEqual(db.execute("SELECT role FROM user_roles WHERE user_id=1 ORDER BY role").fetchall(),
                             [("customer",), ("driver",)])
        admin_auth.logout(token, admin)
        with self.assertRaises(HTTPException) as error:
            auth.current_admin(token)
        self.assertEqual(error.exception.status_code, 401)

    def test_lockout(self):
        for _ in range(5):
            with self.assertRaises(HTTPException) as error:
                admin_auth.login(Response(), dict(self.body, password=secrets.token_hex(16)))
            self.assertEqual(error.exception.status_code, 401)
        with self.assertRaises(HTTPException) as error:
            self.login()
        self.assertEqual(error.exception.status_code, 401)

    def test_expired_session(self):
        token = self.login()
        with auth.connect_db() as db:
            db.execute("UPDATE admin_sessions SET expires_at=now() WHERE user_id=1")
        with self.assertRaises(HTTPException) as error:
            auth.current_admin(token)
        self.assertEqual(error.exception.status_code, 401)

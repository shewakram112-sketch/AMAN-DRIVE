"""Run with httpx2 and the existing local PostgreSQL test instance (001-031).
All schema and fixture changes run inside a transaction that is rolled back.
"""
import os
import secrets
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient
import admin_auth
import auth
import driver_documents
import main
import rides


class MobileTest(unittest.TestCase):
    def setUp(self):
        if os.getenv("POSTGRES_HOST") != "127.0.0.1" or os.getenv("POSTGRES_PORT") != "55432":
            self.fail("Use the local onboarding database on port 55432")
        db = auth.connect_db()
        self.addCleanup(db.close)
        self.enterContext(db.transaction(force_rollback=True))
        migration = Path("migrations/032_mobile_accounts.sql").read_text()
        for _ in range(0 if self._testMethodName == "test_previous_schema" else 2):
            db.execute(migration.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
        self.db = db

        class Connection:
            def __getattr__(self, name):
                return getattr(db, name)

            def commit(self):
                # review_driver explicitly commits. The savepoint owns this operation.
                pass

        @contextmanager
        def connect():
            with db.transaction():
                yield Connection()

        for module in (auth, rides, main, admin_auth, driver_documents):
            self.enterContext(patch.object(module, "connect_db", connect))
        self.enterContext(patch.dict(os.environ, AUTH_MODE="spext",
                                     AUTH_SECRET=secrets.token_hex(32), SPEXT_API_KEY="test"))
        self.codes = {}
        self.enterContext(patch.object(auth, "send_spext_otp",
            lambda phone, code, *_: self.codes.update({phone: code})))
        self.client = self.enterContext(TestClient(main.app))

    def phone(self):
        return "+923" + str(secrets.randbelow(10**9)).zfill(9)

    def call(self, path, token=None, body=None, status=200):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        res = self.client.request("GET" if body is None else "POST", path,
                                  headers=headers, json=body)
        self.assertEqual(res.status_code, status, path)
        return res.json() if res.content else None

    def login(self, phone, role):
        self.call("/auth/request-otp", body={"phone": phone})
        data = dict(phone=phone, role=role, code=self.codes[phone])
        session = self.call("/auth/verify-otp", body=data)
        self.call("/auth/verify-otp", body=data, status=400)
        return session["access_token"]

    def cooldown(self, phone):
        self.db.execute("UPDATE otp_challenges SET resend_after=now() WHERE phone=%s", (phone,))

    def test_previous_schema(self):
        self.assertFalse(auth.mobile_schema_ready(self.db))
        token = self.login(self.phone(), "driver")
        user = self.call("/auth/me", token)
        self.db.execute("UPDATE driver_profiles SET approval_status='approved', reviewed_at=now() WHERE user_id=%s",
                        (user["user_id"],))
        self.call("/rides/available", token)
        self.call("/auth/profile/driver",token,status=503)
        self.call("/auth/logout",token,{},204)
        self.call("/auth/me",token,status=401)

    def test_number_taken_and_retry_limit(self):
        old, new = self.phone(), self.phone()
        token = self.login(old, "customer")
        other = self.login(new, "driver")
        self.cooldown(old)
        self.cooldown(new)
        self.call("/auth/phone/request", token, {"phone": new})
        data = dict(phone=new, old_code=self.codes[old], new_code=self.codes[new])
        self.call("/auth/phone/confirm", token, data, 409)
        for _ in range(5):
            self.call("/auth/phone/confirm", token, dict(data,new_code="bad"), 400)
        self.call("/auth/phone/confirm", token, data, 400)
        self.assertEqual(self.call("/auth/me",token)["phone"],old)
        self.assertEqual(self.call("/auth/me",other)["phone"],new)

    def test_separate_profile_and_logout(self):
        number = self.phone()
        customer = self.login(number, "customer")
        self.cooldown(number)
        driver = self.login(number, "driver")
        self.call("/auth/profile/customer", driver, status=403)
        self.call("/auth/profile/customer", customer, {"phone": self.phone()}, 422)
        self.call("/auth/profile/customer", customer, {"name": "C", "vehicle": "bike"}, 204)
        self.call("/auth/profile/driver", driver, {"name": "D", "alerts": False}, 204)
        self.assertEqual(self.call("/auth/profile/customer", customer)["name"], "C")
        self.assertFalse(self.call("/auth/profile/driver", driver)["alerts"])
        self.call("/auth/logout", driver, {}, 204)
        self.call("/auth/logout", driver, {}, 204)
        self.call("/auth/me", driver, status=401)
        self.assertEqual(self.call("/auth/me", customer)["phone"], number)

    def test_change_phone(self):
        old, new = self.phone(), self.phone()
        token = self.login(old, "customer")
        self.cooldown(old)
        self.call("/auth/phone/request", token, {"phone": new})
        data = dict(phone=new, old_code=self.codes[old], new_code=self.codes[new])
        self.call("/auth/phone/confirm", token, dict(data, old_code="bad"), 400)
        self.call("/auth/verify-otp", body=dict(phone=new, code=self.codes[new], role="customer"), status=400)
        self.assertEqual(self.call("/auth/me", token)["phone"], old)
        self.call("/auth/phone/confirm", token, data, 204)
        self.call("/auth/me", token, status=401)
        self.cooldown(new)
        self.assertEqual(self.call("/auth/me", self.login(new, "customer"))["phone"], new)

    def test_booking_review_and_completion(self):
        customer = self.login(self.phone(), "customer")
        admin_id = self.db.execute("INSERT INTO users(phone) VALUES (%s) RETURNING id",
                                   (self.phone(),)).fetchone()[0]
        salt, password = secrets.token_bytes(16), secrets.token_hex(18)
        email = f"{admin_id}@example.invalid"
        self.db.execute("""INSERT INTO admin_credentials
            (user_id,email,salt,password_hash,can_review_drivers,can_manage_pricing)
            VALUES (%s,%s,%s,%s,true,false)""",
            (admin_id,email,salt,admin_auth._password_hash(password,salt)))
        admin = self.call("/admin/auth/login", body=dict(email=email,password=password))["access_token"]
        drivers = []
        for _ in range(2):
            driver = self.login(self.phone(), "driver")
            drivers.append(driver)
            uid = self.call("/auth/me",driver)["user_id"]
            self.call("/rides/available",driver,status=403)
            details = {"vehicle_type": "bike"}
            self.db.execute("""INSERT INTO driver_applications
                (user_id,status,submitted_revision,details) VALUES (%s,'pending',0,'{"vehicle_type":"bike"}')""", (uid,))
            for kind in driver_documents.required_documents(details):
                self.db.execute("""INSERT INTO driver_documents
                    (id,user_id,document_type,content_type,content,sha256)
                    VALUES (%s,%s,%s,'image/png',%s,%s)""",
                    (secrets.token_hex(16),uid,kind,b"test","0"*64))
            review = f"/auth/admin/drivers/{uid}/review"
            body = dict(decision="approved", reason="Local review", expected_revision=0)
            self.call(review, admin, body, 422)
            self.call(review, admin, dict(body, documents_reviewed=True))
        ride = self.call("/rides",customer,dict(pickup="Start",dropoff="End",
                         booking_mode="local_city",vehicle_type="bike"),201)
        path = f"/rides/{ride['id']}"
        def available(token):
            return [r["id"] for r in self.call("/rides/available", token)]
        first, second = drivers
        self.assertIn(ride["id"],available(first))
        self.call(path+"/decline",first,{})
        self.assertNotIn(ride["id"],available(first))
        self.call(path+"/accept",first,{},409)
        self.assertIn(ride["id"],available(second))
        self.call(path+"/accept",second,{})
        self.call(path+"/complete",second,{},409)
        self.call(path+"/start",second,{})
        self.call(path+"/complete",second,{})
        self.assertEqual(self.call("/rides/mine",customer)[0]["status"],"completed")


if __name__ == "__main__":
    unittest.main()

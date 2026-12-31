"""Run with httpx2 and the existing local PostgreSQL test instance (001-031).
All schema and fixture changes run inside a transaction that is rolled back.
"""
import asyncio
import base64
import io
import os
import secrets
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient
from PIL import Image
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
        if self._testMethodName not in ("test_previous_schema", "test_session_upgrade"):
            migration = Path("migrations/033_customer_profile.sql").read_text()
            for _ in range(2):
                db.execute(migration.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
        if self._testMethodName != "test_previous_schema":
            dispatch = Path("migrations/034_driver_presence.sql").read_text()
            for _ in range(2):
                db.execute(dispatch.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
            operations = Path("migrations/035_trip_operations.sql").read_text()
            for _ in range(2):
                db.execute(operations.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
            help_sql = Path("migrations/036_trip_help.sql").read_text()
            for _ in range(2):
                db.execute(help_sql.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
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

    def test_session_upgrade(self):
        phone = self.phone()
        token = self.login(phone, "customer")
        uid = self.call("/auth/me", token)["user_id"]
        auth.create_session(self.db, "short", uid, "customer", 1)
        auth.create_session(self.db, "driver", uid, "driver", 24)
        migration = Path("migrations/033_customer_profile.sql").read_text()
        self.db.execute(migration.strip().removeprefix("BEGIN;").removesuffix("COMMIT;"))
        for key in (token, "short", "driver"):
            persistent = self.db.execute(
                "SELECT expires_at='infinity' FROM auth_sessions WHERE token_hash=%s",
                (auth.token_digest(key),)).fetchone()[0]
            self.assertEqual(persistent, key == token)
        self.db.execute("UPDATE users SET phone_verified_at=NULL WHERE id=%s", (uid,))
        self.call("/auth/profile/customer", token, {"name": "Test user"}, 403)

    def test_registration_and_persistent_login(self):
        path = "/auth/profile/customer"
        phone = self.phone()
        token = self.login(phone, "customer")
        self.assertTrue(self.call(path, token)["needs_registration"])
        self.call("/rides", token, dict(pickup="Start", dropoff="End"), 403)
        self.call(path, token, {"name": "  "}, 422)
        self.call(path, token, {"name": "First Last"}, 204)
        self.assertIsNone(self.call(path, token)["avatar_url"])
        self.assertTrue(self.db.execute(
            "SELECT expires_at='infinity' FROM auth_sessions WHERE token_hash=%s",
            (auth.token_digest(token),)).fetchone()[0])
        with TestClient(main.app) as reopened:
            self.assertEqual(reopened.get("/auth/me", headers={
                "Authorization": f"Bearer {token}"}).json()["phone"], phone)
        self.call("/auth/logout", token, {}, 204)
        self.call(path, token, status=401)
        self.cooldown(phone)
        restored = self.call(path, self.login(phone, "customer"))
        self.assertEqual(restored["name"], "First Last")
        self.assertFalse(restored["needs_registration"])

    def test_private_picture_and_edits(self):
        path = "/auth/profile/customer"
        token = self.login(self.phone(), "customer")
        def picture(color, fmt="PNG"):
            out = io.BytesIO()
            Image.new("RGB", (500, 400), color).save(out, fmt)
            return base64.b64encode(out.getvalue()).decode()
        self.call(path, token, dict(name="Customer", picture="bad"), 422)
        self.call(path, token, dict(name="Customer", picture=picture("red"),
                  email="owner@example.invalid", addresses=["Home address"]), 204)
        first = self.call(path, token)["avatar_url"]
        self.assertTrue(first.startswith("data:image/jpeg;base64,"))
        other = self.login(self.phone(), "customer")
        profile = self.call(path, other)
        self.assertIsNone(profile["avatar_url"])
        self.assertIsNone(profile["email"])
        self.assertEqual(profile["addresses"], [])
        self.call(path, other, dict(name="Other", user_id=1), 422)
        self.call(path, token, dict(name="Edited"), 204)
        updated = self.call(path, token)
        self.assertEqual(updated["name"], "Edited")
        self.assertEqual(updated["avatar_url"], first)
        for fmt in ("JPEG", "WEBP"):
            self.call(path, token, dict(name="Edited", picture=picture("blue", fmt)), 204)
            self.assertNotEqual(self.call(path, token)["avatar_url"], first)
        self.call(path, token, dict(name="Edited", picture=None), 204)
        self.assertIsNone(self.call(path, token)["avatar_url"])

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
        self.call("/auth/profile/customer", customer, {"name": "Test rider"}, 204)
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
            details = dict(full_name="Test Driver",date_of_birth="1990-01-01",
                           cnic_number="1111122222223",cnic_lifetime=True,license_number="TEST-123",
                           license_category="Bike",license_expiry="2099-12-31",license_back_has_details=False,
                           registration_has_extra_pages=False,vehicle_owned_by_driver=True,vehicle_type="bike",
                           vehicle_registration_number="TEST-123",vehicle_make_model="Test vehicle",
                           vehicle_colour="Black",city="Karachi")
            self.call("/driver/application/submit", driver, details, 422)
            picture=io.BytesIO()
            Image.new("RGB",(32,32),"green").save(picture,format="PNG")
            for kind in driver_documents.required_documents(details):
                uploaded=self.client.put("/driver/documents/"+kind,content=picture.getvalue(),
                    headers={"Authorization": "Bearer "+driver, "Content-Type":"image/png"})
                self.assertEqual(uploaded.status_code,200)
            submitted=self.call("/driver/application/submit", driver, details)
            self.assertEqual(submitted["status"],"pending")
            self.assertEqual(self.client.get(f"/admin/drivers/{uid}/documents/driver_selfie",
                headers={"Authorization":"Bearer "+admin}).content,picture.getvalue())
            review = f"/auth/admin/drivers/{uid}/review"
            body = dict(decision="approved", reason="Local review", expected_revision=submitted["revision"])
            self.call(review, admin, body, 422)
            self.call(review, admin, dict(body, documents_reviewed=True))
            self.online(driver)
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
        self.call(path+"/start",second,{},409)
        self.call(path+"/complete",second,{},409)
        self.assertIsNotNone(self.call(path,customer)["driver_location"])
        self.call(path,first,status=404)
        self.call(path+"/action",second,dict(action="propose",amount=120000))
        self.call(path+"/action",customer,dict(action="confirm",amount=100000),409)
        self.call(path+"/start",second,{},409)
        self.call(path+"/action",customer,dict(action="confirm",amount=120000))
        self.call(path+"/action",second,dict(action="propose",amount=150000),409)
        self.call(path+"/start",second,{})
        self.call(path+"/complete",second,{})
        self.call(path+"/complete",second,{})
        self.call(path+"/action",second,dict(action="cash"))
        self.call(path+"/action",customer,dict(action="rate", stars=5))
        result=self.call(path,customer)
        self.assertIsNone(result["driver_location"])
        self.assertEqual(result["customer_rating"],5)
        self.assertIsNotNone(result["cash_received_at"])
        self.assertEqual(self.db.execute("SELECT commission_paisa FROM driver_commission_ledger WHERE ride_id=%s",
                                        (ride["id"],)).fetchall(), [(12000,)])
        root="/admin/operations/"
        self.call(root+"ride",admin,status=403)
        self.db.execute("UPDATE admin_credentials SET can_manage_pricing=true WHERE user_id=%s",(admin_id,))
        summary=self.call("/rides/driver-commission",second)["balance"]
        self.assertEqual((summary["today_count"],summary["today_net"],summary["week_net"],summary["month_net"],summary["rating"]),
                         (1,108000,108000,108000,5))
        text={"message":"Receipt question"}
        self.call(path+"/help",first,text,404)
        ticket=self.call(path+"/help",customer,text,201)["id"]
        self.call(path+"/help",customer,text,409)
        self.assertEqual(self.call(path,second)["help"],[])
        self.assertEqual(self.call(root+"help",admin)["items"][0]["id"],ticket)
        reply=root+"help/"+str(ticket)
        self.call(reply,admin,{"reply":"Receipt checked"})
        self.call(reply,admin,{"reply":"Another answer"},409)
        self.assertEqual(self.call(path,customer)["help"][0]["reply"],"Receipt checked")
        for scope in ["ride","customer","vehicle","driver"]:
            self.assertTrue(self.call(root+scope,admin)["items"])
        uid=self.call("/auth/me",second)["user_id"]
        for scope in ["vehicle","driver"]:
            for value in [True, False]:
                self.call(f"{root}{scope}/{uid}",admin,dict(blocked=value,reason="Test review"))
                if scope=="vehicle" and value:
                    self.assertEqual(self.call("/rides/available",second),[])
                    self.call("/rides/presence",second,{"point":{"latitude":24,"longitude":67}},403)
        self.call("/auth/me",second,status=401)
        self.assertEqual(self.call("/rides/mine",customer)[0]["status"],"completed")


    def online(self, token, latitude=24.86, longitude=67.01):
        self.call("/rides/presence", token, {"point": dict(latitude=latitude, longitude=longitude)})

    def approved(self, vehicle="bike"):
        token = self.login(self.phone(), "driver")
        uid = self.call("/auth/me", token)["user_id"]
        self.db.execute("UPDATE driver_profiles SET approval_status='approved', reviewed_at=now() WHERE user_id=%s",
                        (uid,))
        self.db.execute("INSERT INTO driver_applications (user_id,status,submitted_revision,details) "
                        "VALUES (%s,'approved',0,jsonb_build_object('vehicle_type',%s::text))", (uid, vehicle))
        return token

    def booking(self, lat, lon, **options):
        customer = self.login(self.phone(), "customer")
        self.call("/auth/profile/customer", customer, {"name": "Test rider"}, 204)
        ride = self.call("/rides", customer, dict(pickup="Start", dropoff="End", booking_mode="local_city",
                         vehicle_type="bike", pickup_latitude=lat, pickup_longitude=lon, **options), 201)
        return customer, ride

    def test_driver_update_channel(self):
        driver = self.approved()
        self.online(driver)
        first = self.call("/rides/updates", driver)
        self.assertEqual(first["ids"], [])
        owner, far = self.booking(31.52, 74.35)
        _, near = self.booking(24.861, 67.012)
        current = self.call("/rides/updates?cursor=" + first["cursor"], driver)
        self.assertEqual(current["ids"], [near["id"], far["id"]])
        self.assertNotEqual(first["cursor"], current["cursor"])
        other = self.approved("rickshaw")
        self.online(other)
        self.assertEqual(self.call("/rides/updates", other)["ids"], [])
        self.call("/rides/presence", driver, {"point": None})
        self.assertEqual(self.call("/rides/updates", driver)["ids"], [])
        self.call("/auth/logout", driver, {}, 204)
        self.call("/rides/updates", driver, status=401)

    def test_push_wakes_and_cleans_up(self):
        async def check():
            signals = rides.RideWakeups()
            original = signals.cursor
            pending = asyncio.create_task(signals.wait(original))
            await asyncio.sleep(0)
            await asyncio.to_thread(signals.publish)
            self.assertNotEqual(await asyncio.wait_for(pending, 1), original)
            self.assertEqual(await signals.wait(signals.cursor, 0.001), signals.cursor)
            self.assertFalse(signals.waiters)
        asyncio.run(check())

    def test_unlimited_distance_and_availability(self):
        driver = self.approved()
        owner, far = self.booking(31.52, 74.35)
        _, near = self.booking(24.861, 67.012)
        _, manual = self.booking(None, None)
        accept = f"/rides/{far['id']}/accept"

        def ids():
            return [row["id"] for row in self.call("/rides/available", driver)]

        self.assertEqual(ids(), [])
        self.call(accept, driver, {}, 409)
        self.online(driver)
        self.assertEqual(ids(), [near["id"], far["id"], manual["id"]])
        self.online(driver, 31.52, 74.35)
        self.assertEqual(ids()[0], far["id"])
        self.db.execute("UPDATE driver_presence SET seen_at=now()-interval '2 minutes'")
        self.assertEqual(ids(), [])
        self.call(accept, driver, {}, 409)
        self.online(driver)
        other = self.approved("rickshaw")
        self.online(other)
        self.assertEqual(self.call("/rides/available", other), [])
        self.call(accept, other, {}, 409)
        self.call(accept, driver, {})
        self.assertEqual(ids(), [])
        self.call(f"/rides/{near['id']}/accept", driver, {}, 409)
        action = f"/rides/{far['id']}/action"
        self.call(action, driver, dict(action="propose",amount=50000))
        self.call(action, owner, dict(action="confirm",amount=50000))
        self.call(f"/rides/{far['id']}/start", driver, {})
        self.assertEqual(ids(), [])
        self.call(f"/rides/{far['id']}/complete", driver, {})
        self.assertIn(near["id"], ids())
        self.call("/rides/presence", driver, {"point": None})
        self.assertEqual(ids(), [])

    def test_public_notices_and_private_cache(self):
        for page in ["/privacy","/account-deletion"]:
            response=self.client.get(page)
            self.assertEqual(response.status_code,200)
            self.assertIn("text/html",response.headers["content-type"])
        self.assertEqual(self.client.get("/auth/me").headers["cache-control"],"no-store")

    def test_cancel_and_privacy(self):
        customer, ride = self.booking(24, 67)
        driver = self.approved()
        self.online(driver)
        path = f"/rides/{ride['id']}"
        self.call(path+"/accept", driver, {})
        self.call(path+"/action", driver, {"action":"cancel"})
        data = self.call(path, customer)
        self.assertEqual(data["cancelled_by"], "driver")
        self.assertIsNone(data["driver_location"])
        self.call(path+"/start",driver,{},409)

    def test_distant_five_quotes(self):
        customer, ride = self.booking(31.52, 74.35, multi_offer=True, offer_paisa=100000,
                                      destination_point=dict(latitude=31.55, longitude=74.36))
        path = f"/rides/{ride['id']}/offers"
        drivers = [self.approved() for _ in range(6)]
        body = dict(offer_id=ride["offer"]["id"], driver_location=dict(latitude=24.86, longitude=67.01))
        self.call(path+"/driver-assent", drivers[0], body, 404)
        rule=self.db.execute("""INSERT INTO fare_rules
            (booking_mode,vehicle_type,base_paisa,per_kilometer_paisa,minimum_paisa,effective_from)
            VALUES ('local_city','bike',15000,2000,16000,now()) RETURNING id""").fetchone()[0]
        self.db.execute("INSERT INTO driver_cost_rules VALUES (%s,2,26000,100,50,50,18000,0,0)",(rule,))
        with patch.object(rides, "_road_leg", return_value=(10000, 900)):
            for index, driver in enumerate(drivers):
                self.online(driver)
                self.call(path+"/driver-assent", driver, body, 200 if index < 5 else 409)
        rows = self.db.execute("SELECT id FROM ride_driver_quotes WHERE ride_id=%s ORDER BY id",
                               (ride["id"],)).fetchall()
        self.assertEqual(len(rows), 5)
        choice = {"quote_id": rows[0][0]}
        self.call("/rides/presence", drivers[0], {"point": None})
        self.call(path+"/select-driver", customer, choice, 409)
        self.online(drivers[0])
        self.call(path+"/select-driver", customer, choice)
        offer=self.db.execute("SELECT max(id) FROM ride_fare_offers WHERE ride_id=%s",(ride["id"],)).fetchone()[0]
        self.call(path+"/lock",customer,dict(offer_id=offer))
        trip=f"/rides/{ride['id']}"
        self.call(trip+"/action",drivers[0],dict(action="propose",amount=40000),409)
        self.call(trip+"/start",drivers[0],{})
        self.call(trip+"/complete",drivers[0],{})
        self.assertEqual(self.db.execute("SELECT commission_paisa FROM driver_commission_ledger WHERE ride_id=%s",
                                         (ride["id"],)).fetchone()[0],10000)


if __name__ == "__main__":
    unittest.main()

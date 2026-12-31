"""Real HTTP checks for tools/usb_server.py, using its private console log."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.request import Request, build_opener, ProxyHandler
from urllib.error import HTTPError
import io
import json
import secrets
import sys

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from driver_documents import required_documents

BASE = "http://127.0.0.1:18765"


def call(path, token=None, body=None, status=200):
    headers = {"Authorization": "Bearer " + token} if token else {}
    data = None
    method = "GET"
    if isinstance(body, bytes):
        method, data = "PUT", body
        headers["Content-Type"] = "image/png"
    elif body is not None:
        method, data = "POST", json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = Request(BASE+path, data=data, headers=headers, method=method)
    try:
        response = build_opener(ProxyHandler({})).open(req, timeout=30)
    except HTTPError as error:
        response = error
    with response:
        raw = response.read()
        if response.status != status:
            raise AssertionError((path, response.status, status, raw[:140] if response.status >= 400 else None))
        if response.headers.get_content_type().startswith("image/"):
            return raw
        return json.loads(raw) if raw else None


def logged(prefix):
    lines = Path(sys.argv[1]).read_text().splitlines()
    return next(line.split()[-1] for line in reversed(lines) if line.startswith(prefix))


def login(role):
    phone = "+923%09d" % secrets.randbelow(10**9)
    call("/auth/request-otp", body={"phone": phone})
    body = dict(phone=phone, role=role, code=logged("OTP "+phone+" "))
    token = call("/auth/verify-otp", body=body)["access_token"]
    call("/auth/verify-otp", body=body, status=400)
    return token


def driver(admin, i):
    token = login("driver")
    uid = call("/auth/me", token)["user_id"]
    call("/rides/available", token, status=403)
    details = dict(full_name="USB Driver", date_of_birth="1990-01-01",
                   cnic_number="1111122222223", cnic_lifetime=True, license_number="LAB-123",
                   license_category="Bike", license_expiry="2099-12-31", license_back_has_details=False,
                   registration_has_extra_pages=False, vehicle_owned_by_driver=True, vehicle_type="bike",
                   vehicle_registration_number=f"LAB-{i+100}", vehicle_make_model="Lab bike",
                   vehicle_colour="Black", city="Karachi")
    pic = io.BytesIO()
    Image.new("RGB", (32, 32), "green").save(pic, format="PNG")
    for kind in required_documents(details):
        call("/driver/documents/"+kind, token, pic.getvalue())
    revision = call("/driver/application/submit", token, details)["revision"]
    assert call(f"/admin/drivers/{uid}/documents/driver_selfie", admin) == pic.getvalue()
    call(f"/auth/admin/drivers/{uid}/review", admin, dict(decision="approved",
         reason="USB test", expected_revision=revision, documents_reviewed=True))
    return token


def run():
    assert call("/health")["database"] == "connected"
    admin = call("/admin/auth/login", body=dict(email="admin@example.invalid",
                 password=logged("ADMIN admin@example.invalid ")))["access_token"]
    customer = login("customer")
    call("/auth/profile/customer", customer, {"name": "USB Rider"}, 204)
    drivers = [driver(admin, i) for i in range(6)]
    print("Registration, OTP replay rejection, uploads, permissions and approval OK")
    loc = dict(latitude=24.86, longitude=67.01)
    for d in drivers:
        call("/rides/presence", d, {"point": loc})
    base = dict(pickup="Start", dropoff="End", booking_mode="local_city", vehicle_type="bike",
                pickup_latitude=31.52, pickup_longitude=74.35)
    ride = call("/rides", customer, dict(base, multi_offer=True, offer_paisa=100000,
                destination_point=dict(latitude=31.55, longitude=74.36)), 201)
    path = "/rides/"+str(ride["id"])
    offers = path+"/offers"
    for i, d in enumerate(drivers):
        assert ride["id"] in call("/rides/updates", d)["ids"]
        call(offers+"/driver-assent", d, dict(offer_id=ride["offer"]["id"],
             driver_location=loc, quote_paisa=100000+i*1000), 200 if i < 5 else 409)
    quotes = call(offers, customer)["quotes"]
    assert len(quotes) == 5
    call(offers+"/select-driver", customer, {"quote_id":quotes[0]["id"]})
    current = max(o["id"] for o in call(offers, customer)["offers"])
    call(offers+"/lock", customer, {"offer_id":current})
    call(path+"/start", drivers[0], {})
    call(path+"/waiting", drivers[0], {"minutes": 3})
    call(path+"/waiting/decision", customer, {"decision": "approved"})
    call(path+"/destination-change", drivers[0], dict(dropoff="New end",
        destination=dict(latitude=31.57, longitude=74.38)))
    call(path+"/destination-change/decision", customer, {"decision": "approved"})
    assert call(path, customer)["dropoff"] == "New end"
    call(path+"/complete", drivers[0], {})
    print("Waiting approval and revised destination OK")
    print("Long distance, five quotes, sixth rejection, selection, lock and completion OK")
    ride = call("/rides", customer, base, 201)
    path = "/rides/"+str(ride["id"])
    def accept(d):
        try:
            call(path+"/accept", d, {})
            return d
        except AssertionError as error:
            if error.args[0][1] != 409:
                raise
    with ThreadPoolExecutor(max_workers=2) as pool:
        winners = list(filter(None, pool.map(accept, drivers[1:3])))
    assert len(winners) == 1
    d = winners[0]
    assert call(path, customer)["driver_location"]
    call(path+"/start", d, {}, 409)
    call(path+"/action", d, dict(action="propose", amount=120000))
    call(path+"/action", customer, dict(action="confirm", amount=100000), 409)
    call(path+"/action", customer, dict(action="confirm", amount=120000))
    call(path+"/start", d, {})
    call(path+"/complete", d, {})
    call(path+"/complete", d, {})
    call(path+"/action", d, dict(action="cash"))
    call(path+"/action", customer, dict(action="rate", stars=5))
    assert call(path, customer)["driver_location"] is None
    assert call("/rides/driver-commission", d)["balance"]["today_net"] == 108000
    print("Concurrent acceptance, direct fare, cash, rating, single commission and GPS privacy OK")
    root = "/admin/operations/"
    ticket = call(path+"/help", customer, {"message":"Check receipt"}, 201)["id"]
    assert call(path, d)["help"] == []
    call(root+f"help/{ticket}", admin, {"reply":"Receipt checked"})
    assert call(path, customer)["help"][0]["reply"] == "Receipt checked"
    for scope in ("ride","driver","vehicle","customer","help"):
        assert call(root+scope, admin)["items"]
    uid = call("/auth/me", d)["user_id"]
    assert call("/admin/pricing/daily-driver-report", admin)["drivers"]
    payments = f"/admin/pricing/drivers/{uid}"
    entries = call(payments+"/unpaid-commission", admin)["entries"]
    assert len(entries) == 1 and entries[0]["commission_paisa"] == 12000
    entry = payments+f"/commission/{entries[0]['id']}/record-payment"
    assert call(entry, admin, {}) == call(entry, admin, {})
    assert not call(payments+"/unpaid-commission", admin)["entries"]
    print("Daily report, unpaid balance, payment retry OK")
    for token in drivers:
        call("/rides/presence", token, {"point":None})
        assert call("/rides/updates",token)["ids"] == []
    for scope in ("vehicle","driver"):
        for blocked in (True, False):
            call(root+f"{scope}/{uid}", admin, dict(blocked=blocked, reason="USB review"))
    call("/auth/me", d, status=401)
    assert len(call("/rides/mine", customer)) == 2
    remove = login("customer")
    remove_id = call("/auth/me", remove)["user_id"]
    call("/auth/account-deletion-request", remove, {})
    call(f"/auth/admin/account-deletion-requests/{remove_id}/complete", admin, {})
    call("/auth/me", remove, status=401)
    print("New disposable account deletion and token revocation OK")
    call("/auth/logout", customer, {}, 204)
    call("/auth/me", customer, status=401)
    call("/admin/auth/logout", admin, {}, 204)
    print("Private support, history, administration, offline and logout OK")


if __name__ == "__main__":
    run()

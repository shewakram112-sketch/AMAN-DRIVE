"""Authenticated mobile profiles. The login phone belongs to users, not a role."""
import base64
import hmac
import io
from typing import Annotated, Literal

from PIL import Image, ImageOps

import psycopg
from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field, SecretStr

import auth
from fares import VehicleType

router = APIRouter(prefix="/auth", tags=["Mobile accounts"])
Role = Literal["customer", "driver"]


class Settings(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    name: str = Field(max_length=60)
    vehicle: VehicleType | None = None
    alerts: bool = True
    email: str | None = Field(None, max_length=254, pattern=r"^[^@\s]+@[^@\s]+[.][^@\s]+$")
    picture: str | None = Field(None, max_length=6990508, repr=False)
    addresses: list[Annotated[str, Field(min_length=1, max_length=200)]] = Field(
        default_factory=list, max_length=20
    )


def avatar_url(encoded):
    if encoded is None:
        return None
    try:
        raw = base64.b64decode(encoded, validate=True)
        if len(raw) > 5 * 1024 * 1024:
            raise ValueError
        with Image.open(io.BytesIO(raw), formats=("JPEG", "PNG", "WEBP")) as image:
            if image.width * image.height > 16000000 or getattr(image, "is_animated", False):
                raise ValueError
            image.thumbnail((384, 384))
            rgb = ImageOps.exif_transpose(image).convert("RGB")
            rgb.info.clear()
            output = io.BytesIO()
            rgb.save(output, "JPEG", quality=85)
        # A private data URL avoids public files, stale paths and orphan uploads.
        return "data:image/jpeg;base64," + base64.b64encode(output.getvalue()).decode()
    except (ValueError, OSError, SyntaxError, Image.DecompressionBombError):
        raise HTTPException(422, "Choose a JPEG, PNG or WebP up to 5 MB and 16 MP") from None


def check_role(user, role):
    if role not in user["roles"]:
        raise HTTPException(403, "Sign in for this role")


@router.get("/profile/{role}")
def profile(role: Role, response: Response, user=Depends(auth.current_user)):
    check_role(user, role)
    response.headers["Cache-Control"] = "no-store"
    with auth.connect_db() as conn:
        if not auth.mobile_schema_ready(conn):
            raise HTTPException(503, "Profiles are not available yet")
        if role == "customer":
            if not auth.customer_profile_ready(conn):
                raise HTTPException(503, "Customer profile migration required")
            row = conn.execute(
                """SELECT r.display_name, r.preferred_vehicle, r.ride_alerts, u.phone,
                          u.full_name, r.customer_email, r.avatar_url, r.saved_addresses
                   FROM user_roles r JOIN users u ON u.id=r.user_id
                   WHERE r.user_id=%s AND r.role='customer'""", (user["user_id"],)
            ).fetchone()
            if not row:
                raise HTTPException(403, "Role unavailable")
            return {"name": row[0] or row[4] or "", "vehicle": row[1], "alerts": row[2],
                    "phone": row[3], "email": row[5], "avatar_url": row[6],
                    "addresses": row[7], "configured": row[0] is not None,
                    "needs_registration": not (row[0] or "").strip()}
        row = conn.execute(
            """SELECT r.display_name, r.preferred_vehicle, r.ride_alerts,
                      u.phone, u.full_name, a.details->>'full_name'
               FROM user_roles r JOIN users u ON u.id=r.user_id
               LEFT JOIN driver_applications a ON a.user_id=u.id AND r.role='driver'
               WHERE r.user_id=%s AND r.role=%s""", (user["user_id"], role)
        ).fetchone()
    if not row:
        raise HTTPException(403, "Role unavailable")
    return {"name": row[0] if row[0] is not None else (row[5] or row[4] or ""),
            "vehicle": row[1], "alerts": row[2], "phone": row[3],
            "configured": row[0] is not None}


@router.post("/profile/{role}", status_code=204)
def save_profile(role: Role, body: Settings, user=Depends(auth.current_user)):
    check_role(user, role)
    optional = body.model_fields_set & {"email", "picture", "addresses"}
    if role == "customer" and not body.name:
        raise HTTPException(422, "Full name required")
    if role == "driver" and optional:
        raise HTTPException(422, "Customer settings only")
    if role == "driver" and body.vehicle is not None:
        raise HTTPException(422, "Driver vehicles require application review")
    with auth.connect_db() as conn:
        if not auth.mobile_schema_ready(conn):
            raise HTTPException(503, "Profiles are not available yet")
        if role == "customer":
            if not auth.customer_profile_ready(conn):
                raise HTTPException(503, "Customer profile migration required")
            if not conn.execute(
                "SELECT 1 FROM users WHERE id=%s AND phone_verified_at IS NOT NULL",
                (user["user_id"],)
            ).fetchone():
                raise HTTPException(403, "Verify your mobile number first")
            conn.execute(
                """UPDATE user_roles SET
                    display_name=%s, preferred_vehicle=%s, ride_alerts=%s,
                    customer_email=CASE WHEN %s THEN %s ELSE customer_email END,
                    avatar_url=CASE WHEN %s THEN %s ELSE avatar_url END,
                    saved_addresses=CASE WHEN %s THEN %s::text[] ELSE saved_addresses END
                   WHERE user_id=%s AND role='customer'""",
                (body.name, body.vehicle, body.alerts,
                 "email" in optional, body.email, "picture" in optional, avatar_url(body.picture),
                 "addresses" in optional, body.addresses, user["user_id"]),
            )
        else:
            conn.execute(
                """UPDATE user_roles SET display_name=%s, preferred_vehicle=%s, ride_alerts=%s
               WHERE user_id=%s AND role=%s""",
                (body.name, body.vehicle, body.alerts, user["user_id"], role),
            )
    return Response(status_code=204)


@router.post("/logout", status_code=204)
def logout(credentials=Depends(auth.bearer)):
    if not credentials:
        raise HTTPException(401, "Sign in required")
    auth.require_auth_mode()
    with auth.connect_db() as conn:
        conn.execute(
            """UPDATE auth_sessions SET revoked_at=now()
               WHERE token_hash=%s AND revoked_at IS NULL""",
            (auth.token_digest(credentials.credentials),),
        )
    return Response(status_code=204)


class ChangePhone(auth.PhoneRequest):
    model_config = ConfigDict(extra="forbid")


class ConfirmPhone(ChangePhone):
    old_code: SecretStr
    new_code: SecretStr


def binding(user, credentials, new_phone):
    if credentials.credentials.startswith(auth.DEV_SESSION_PREFIX) or user["mode"] != "spext":
        raise HTTPException(403, "Phone change requires SMS sign-in")
    if new_phone == user["phone"]:
        raise HTTPException(422, "Choose a different number")
    return f"{auth.token_digest(credentials.credentials)}:{user['phone']}:{new_phone}"


@router.post("/phone/request")
def request_change(body: ChangePhone, user=Depends(auth.current_user),
                   credentials=Depends(auth.bearer)):
    change = binding(user, credentials, body.phone)
    # The current number's cooldown limits requests across different targets.
    for phone in (user["phone"], body.phone):
        auth._request_otp(auth.PhoneRequest(phone=phone), change=change)
    return {"expires_in": 180, "resend_after": 60}


@router.post("/phone/confirm", status_code=204)
def confirm_change(body: ConfirmPhone, user=Depends(auth.current_user),
                   credentials=Depends(auth.bearer)):
    change = binding(user, credentials, body.phone)
    codes = {user["phone"]: body.old_code.get_secret_value(),
             body.phone: body.new_code.get_secret_value()}
    valid = True
    try:
        with auth.connect_db() as conn:
            for phone, code in sorted(codes.items()):
                row = conn.execute(
                    """SELECT code_hash FROM otp_challenges WHERE phone=%s
                       AND consumed_at IS NULL AND failed_attempts < 5
                       AND expires_at > clock_timestamp() FOR UPDATE""", (phone,)
                ).fetchone()
                digest = auth.code_digest(phone, code, user["mode"], change=change)
                if not row or not hmac.compare_digest(row[0], digest):
                    valid = False
                    if row:
                        conn.execute(
                            "UPDATE otp_challenges SET failed_attempts=failed_attempts+1 WHERE phone=%s",
                            (phone,),
                        )
            if valid:
                current = conn.execute(
                    """SELECT 1 FROM auth_sessions WHERE token_hash=%s AND user_id=%s
                       AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR UPDATE""",
                    (auth.token_digest(credentials.credentials), user["user_id"]),
                ).fetchone()
                if not current:
                    raise HTTPException(401, "Sign in required")
                updated = conn.execute(
                    """UPDATE users SET phone=%s, phone_verified_at=now()
                       WHERE id=%s AND phone=%s RETURNING id""",
                    (body.phone, user["user_id"], user["phone"]),
                ).fetchone()
                if not updated:
                    raise HTTPException(409, "Account changed. Sign in again.")
                conn.execute("UPDATE otp_challenges SET consumed_at=now() WHERE phone=ANY(%s)",
                             (list(codes),))
                conn.execute("UPDATE auth_sessions SET revoked_at=now() WHERE user_id=%s AND revoked_at IS NULL",
                             (user["user_id"],))
    except psycopg.errors.UniqueViolation:
        raise HTTPException(409, "Number unavailable") from None
    if not valid:
        raise HTTPException(400, "Invalid or expired codes")
    return Response(status_code=204)

"""Role-scoped administration. Mutations require both administrator permissions."""
from typing import Literal
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from psycopg.rows import dict_row
import auth

router = APIRouter(prefix="/admin/operations")
Scope = Literal["customer", "driver", "vehicle"]


def operator(admin=Depends(auth.current_admin)):
    if not (admin["can_manage_pricing"] and admin["can_review_drivers"]):
        raise HTTPException(403, "Full administrator permissions required")
    return admin


@router.get("/{scope}")
def records(scope: Literal["customer", "driver", "vehicle", "ride", "help"],
            q: str = Query("", max_length=80), before: int | None = Query(None, gt=0),
            admin=Depends(operator)):
    with auth.connect_db() as db, db.cursor(row_factory=dict_row) as cur:
        if scope == "help":
            sql = """SELECT id, 'Trip #' || ride_id || ' · ' || role AS title, sender, message, created_at,
                            CASE WHEN reply IS NULL THEN 'Open' ELSE 'Answered' END AS status,
                            reply, replied_at FROM trip_help"""
            params = ()
        elif scope == "ride":
            sql = """
                SELECT r.id, r.pickup || ' → ' || r.dropoff AS title, r.status, r.created_at,
                       r.vehicle_type, r.customer_user_id, r.driver_user_id, r.completed_at,
                       r.booking_mode, r.cancelled_by, r.customer_rating, r.cash_received_at,
                       l.transportation_fare_paisa, l.commission_paisa, w.amount_paisa AS waiting_paisa
                FROM rides r LEFT JOIN driver_commission_ledger l ON l.ride_id=r.id
                LEFT JOIN ride_waiting_requests w ON w.ride_id=r.id AND w.status='approved'
            """
            params = ()
        else:
            sql = """
                SELECT u.id, coalesce(nullif(r.display_name,''), a.details->>'full_name',u.phone) AS title,
                       u.phone, u.created_at, d.approval_status, a.details->>'city' AS city,
                       a.details->>'vehicle_type' AS vehicle_type,
                       a.details->>'vehicle_registration_number' AS registration,
                       a.details->>'vehicle_make_model' AS model,
                       a.details->>'vehicle_colour' AS colour,
                       CASE WHEN %s THEN d.vehicle_hold ELSE r.suspended END AS blocked
                FROM users u JOIN user_roles r ON r.user_id=u.id
                LEFT JOIN driver_profiles d ON d.user_id=u.id AND r.role='driver'
                LEFT JOIN driver_applications a ON a.user_id=d.user_id
                WHERE r.role=%s AND (NOT %s OR a.details->>'vehicle_type' IS NOT NULL)
            """
            params = (scope == "vehicle", "driver" if scope == "vehicle" else scope, scope == "vehicle")
        cur.execute("SELECT * FROM (" + sql + """) items
            WHERE id < %s AND strpos(lower(to_jsonb(items)::text),lower(%s)) > 0
            ORDER BY id DESC LIMIT 51""", (*params, before or 9223372036854775807, q.strip()))
        rows = cur.fetchall()
        return {"items": rows[:50], "before": rows[49]["id"] if len(rows)>50 else None}


class Reply(BaseModel):
    reply: str = Field(min_length=2, max_length=1000)


@router.post("/help/{ticket}")
def answer(ticket: int, body: Reply, admin=Depends(operator)):
    if len(body.reply.strip()) < 2:
        raise HTTPException(422,"Enter a reply")
    with auth.connect_db() as db:
        changed = db.execute("""UPDATE trip_help SET reply=%s,reviewer=%s,replied_at=clock_timestamp()
                                WHERE id=%s AND reply IS NULL""",
                             (body.reply.strip(),admin["user_id"],ticket))
        if not changed.rowcount:
            raise HTTPException(409, "Request already resolved or unavailable")
    return {"answered": True}


class Access(BaseModel):
    blocked: bool
    reason: str = Field(min_length=3, max_length=250)


@router.post("/{scope}/{uid}")
def access(scope: Scope, uid: int, body: Access, admin=Depends(operator)):
    if len(body.reason.strip()) < 3:
        raise HTTPException(422, "Give a reason for this change")
    role = "driver" if scope == "vehicle" else scope
    with auth.connect_db() as db:
        db.execute("LOCK TABLE rides IN SHARE ROW EXCLUSIVE MODE")
        if body.blocked and db.execute("""
            SELECT 1 FROM rides WHERE status IN ('requested','accepted','in_progress')
            AND CASE WHEN %s THEN driver_user_id ELSE customer_user_id END=%s
            AND NOT EXISTS (SELECT 1 FROM ride_negotiations n WHERE n.ride_id=rides.id
                            AND rides.status='requested' AND n.expires_at<=now())
        """, (role == "driver", uid)).fetchone():
            raise HTTPException(409, "Resolve active trips before blocking access")
        if scope == "vehicle":
            updated = db.execute("UPDATE driver_profiles SET vehicle_hold=%s WHERE user_id=%s",
                                 (body.blocked, uid))
        else:
            updated = db.execute("UPDATE user_roles SET suspended=%s WHERE user_id=%s AND role=%s",
                                 (body.blocked, uid, role))
        if not updated.rowcount:
            raise HTTPException(404, "Record not found")
        if body.blocked:
            if role == "driver":
                db.execute("DELETE FROM driver_presence WHERE driver_id=%s", (uid,))
            if scope != "vehicle":
                db.execute("""UPDATE auth_sessions SET revoked_at=now() WHERE user_id=%s
                    AND revoked_at IS NULL AND (selected_role IS NULL OR selected_role=%s)""", (uid, role))
        db.execute("""INSERT INTO operations_audit(actor,subject,scope,blocked,reason)
                      VALUES (%s,%s,%s,%s,%s)""",
                   (admin["user_id"], uid, scope, body.blocked, body.reason.strip()))
        return {"blocked": body.blocked}

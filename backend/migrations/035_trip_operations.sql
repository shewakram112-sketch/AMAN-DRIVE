BEGIN;
SET LOCAL lock_timeout = '5s';
ALTER TABLE user_roles ADD COLUMN IF NOT EXISTS suspended boolean NOT NULL DEFAULT false;
ALTER TABLE driver_profiles ADD COLUMN IF NOT EXISTS vehicle_hold boolean NOT NULL DEFAULT false;
ALTER TABLE rides
    ADD COLUMN IF NOT EXISTS direct_paisa integer CHECK (direct_paisa > 0),
    ADD COLUMN IF NOT EXISTS direct_confirmed boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS cash_received_at timestamptz,
    ADD COLUMN IF NOT EXISTS customer_rating smallint CHECK (customer_rating BETWEEN 1 AND 5),
    ADD COLUMN IF NOT EXISTS cancelled_by text CHECK (cancelled_by IN ('customer','driver'));
CREATE TABLE IF NOT EXISTS operations_audit (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    actor bigint REFERENCES users(id) ON DELETE SET NULL,
    subject bigint REFERENCES users(id) ON DELETE SET NULL,
    scope text NOT NULL, blocked boolean NOT NULL, reason text NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE OR REPLACE VIEW available_driver_locations AS
    SELECT p.driver_id, p.latitude, p.longitude, a.details->>'vehicle_type' AS category
    FROM driver_presence p
    JOIN auth_sessions s ON s.token_hash = p.session_hash AND s.user_id = p.driver_id
    JOIN driver_profiles d ON d.user_id = p.driver_id
    JOIN user_roles r ON r.user_id=d.user_id AND r.role='driver'
    JOIN driver_applications a ON a.user_id = p.driver_id
    WHERE s.revoked_at IS NULL AND s.expires_at > statement_timestamp()
      AND p.seen_at > statement_timestamp() - interval '60 seconds'
      AND d.approval_status = 'approved' AND NOT d.vehicle_hold AND NOT r.suspended
      AND NOT EXISTS (
          SELECT 1 FROM rides busy WHERE busy.driver_user_id = p.driver_id
          AND busy.status IN ('accepted','in_progress')
      );
COMMIT;

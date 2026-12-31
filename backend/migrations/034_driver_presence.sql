BEGIN;
SET LOCAL lock_timeout = '5s';

-- One current position per driver. Never append location history.
CREATE TABLE IF NOT EXISTS driver_presence (
    driver_id bigint PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    session_hash text NOT NULL REFERENCES auth_sessions(token_hash) ON DELETE CASCADE,
    latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    seen_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE OR REPLACE VIEW available_driver_locations AS
    SELECT p.driver_id, p.latitude, p.longitude, a.details->>'vehicle_type' AS category
    FROM driver_presence p
    JOIN auth_sessions s ON s.token_hash = p.session_hash AND s.user_id = p.driver_id
    JOIN driver_profiles d ON d.user_id = p.driver_id
    JOIN driver_applications a ON a.user_id = p.driver_id
    WHERE s.revoked_at IS NULL AND s.expires_at > statement_timestamp()
      AND p.seen_at > statement_timestamp() - interval '60 seconds'
      AND d.approval_status = 'approved'
      AND NOT EXISTS (
          SELECT 1 FROM rides busy WHERE busy.driver_user_id = p.driver_id
          AND busy.status IN ('accepted','in_progress')
      );
COMMIT;

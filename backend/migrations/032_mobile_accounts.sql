BEGIN;
SET LOCAL lock_timeout = '5s';
ALTER TABLE user_roles
    ADD COLUMN IF NOT EXISTS display_name varchar(60),
    ADD COLUMN IF NOT EXISTS preferred_vehicle text,
    ADD COLUMN IF NOT EXISTS ride_alerts boolean NOT NULL DEFAULT true;
ALTER TABLE auth_sessions ADD COLUMN IF NOT EXISTS selected_role text
    CHECK (selected_role IN ('customer','driver'));

CREATE TABLE IF NOT EXISTS ride_declines (
    ride_id bigint NOT NULL REFERENCES rides(id) ON DELETE CASCADE,
    driver_user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    declined_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (ride_id, driver_user_id)
);
COMMIT;

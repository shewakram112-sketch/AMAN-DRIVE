BEGIN;
SET LOCAL lock_timeout='5s';
CREATE TABLE IF NOT EXISTS trip_help (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ride_id bigint NOT NULL REFERENCES rides(id) ON DELETE CASCADE,
    sender bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('driver','customer')),
    message text NOT NULL CHECK (length(btrim(message)) BETWEEN 5 AND 1000),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    reply text CHECK (length(btrim(reply)) BETWEEN 2 AND 1000),
    replied_at timestamptz,
    reviewer bigint REFERENCES users(id) ON DELETE SET NULL,
    CHECK ((reply IS NULL) = (replied_at IS NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS trip_help_open ON trip_help(ride_id,sender) WHERE reply IS NULL;
CREATE INDEX IF NOT EXISTS trip_help_history ON trip_help(sender,ride_id,id DESC);
COMMIT;

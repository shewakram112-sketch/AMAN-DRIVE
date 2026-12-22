BEGIN;
SET LOCAL lock_timeout = '5s';

-- Private role data is deleted with the existing account deletion workflow.
ALTER TABLE user_roles
    ADD COLUMN IF NOT EXISTS customer_email varchar(254),
    ADD COLUMN IF NOT EXISTS avatar_url text,
    ADD COLUMN IF NOT EXISTS saved_addresses text[] NOT NULL DEFAULT '{}';

-- Preserve active 24-hour OTP logins only. Test tokens have a one-hour lifetime.
UPDATE auth_sessions s SET expires_at = 'infinity'
FROM users u
WHERE s.user_id = u.id AND u.phone_verified_at IS NOT NULL
  AND s.selected_role = 'customer' AND s.revoked_at IS NULL
  AND s.expires_at > now() AND s.expires_at = s.created_at + interval '24 hours';
COMMIT;

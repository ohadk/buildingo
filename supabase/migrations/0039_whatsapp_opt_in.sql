-- ====================================================================
-- 0039_whatsapp_opt_in.sql
-- When the user agreed to receive WhatsApp notifications.
-- NULL = not opted in (the default). A timestamp rather than a boolean
-- so there is a record of when consent was given.
-- ====================================================================

ALTER TABLE users
  ADD COLUMN IF NOT EXISTS whatsapp_opt_in_at TIMESTAMPTZ;

COMMENT ON COLUMN users.whatsapp_opt_in_at IS
  'When the user agreed to receive WhatsApp notifications. NULL = off (default).';

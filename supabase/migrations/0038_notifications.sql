-- ====================================================================
-- 0038_notifications.sql
-- Per-user in-app inbox. One row per notification; read_at NULL = unread.
-- Rows are written only by the API (service role) through notifyUser().
-- ====================================================================

CREATE TABLE IF NOT EXISTS notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    building_id UUID NOT NULL REFERENCES buildings(id) ON DELETE CASCADE,
    type TEXT NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    data JSONB NOT NULL DEFAULT '{}'::jsonb,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
    ON notifications (user_id, created_at DESC);

ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS superadmin_all_notifications ON notifications;
CREATE POLICY superadmin_all_notifications ON notifications FOR ALL
    USING (is_super_admin()) WITH CHECK (is_super_admin());

DROP POLICY IF EXISTS view_own_notifications ON notifications;
CREATE POLICY view_own_notifications ON notifications FOR SELECT
    USING (user_id = app_user_id());

-- INSERT only: marking your own rows read must not wake every app in the building.
DROP TRIGGER IF EXISTS trg_notifications_notify ON notifications;
CREATE TRIGGER trg_notifications_notify
    AFTER INSERT ON notifications
    FOR EACH ROW EXECUTE FUNCTION notify_building_change();

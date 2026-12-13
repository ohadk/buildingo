import { ApiError } from "@/lib/auth/session";
import type { supabaseAdmin } from "@/lib/supabase/admin";

type Db = ReturnType<typeof supabaseAdmin>;

/** How many of the newest notifications the list endpoint returns. */
export const LIST_LIMIT = 50;

/** Ceiling for the unread badge; the app shows "99+" beyond 99. */
export const UNREAD_COUNT_CAP = 100;

/** The user's unread notifications, counted up to UNREAD_COUNT_CAP. */
export async function unreadCountFor(db: Db, userId: string): Promise<number> {
  const { data, error } = await db
    .from("notifications")
    .select("id")
    .eq("user_id", userId)
    .is("read_at", null)
    .limit(UNREAD_COUNT_CAP);
  if (error) throw new ApiError(500, error.message);
  return data?.length ?? 0;
}

import { NextRequest, NextResponse } from "next/server";
import { ApiError, getCurrentUser, withErrorHandling } from "@/lib/auth/session";
import { LIST_LIMIT, unreadCountFor } from "@/lib/notifications-inbox";
import { supabaseAdmin } from "@/lib/supabase/admin";

/** GET /api/notifications — the caller's inbox, newest first. */
export const GET = withErrorHandling(async (req: NextRequest) => {
  const user = await getCurrentUser(req);

  const db = supabaseAdmin();
  const { data, error } = await db
    .from("notifications")
    .select("id, type, title, body, data, read_at, created_at")
    .eq("user_id", user.id)
    .order("created_at", { ascending: false })
    .limit(LIST_LIMIT);
  if (error) throw new ApiError(500, error.message);

  return NextResponse.json({
    notifications: data ?? [],
    unreadCount: await unreadCountFor(db, user.id),
  });
});

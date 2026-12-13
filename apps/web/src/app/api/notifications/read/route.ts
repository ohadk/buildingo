import { NextRequest, NextResponse } from "next/server";
import { z } from "zod";
import { ApiError, getCurrentUser, withErrorHandling } from "@/lib/auth/session";
import { unreadCountFor } from "@/lib/notifications-inbox";
import { supabaseAdmin } from "@/lib/supabase/admin";

const bodySchema = z.object({
  ids: z.array(z.string().uuid()).max(100).optional(),
});

/**
 * POST /api/notifications/read — mark the caller's notifications as read.
 * No `ids` means all of them; an empty list means none.
 */
export const POST = withErrorHandling(async (req: NextRequest) => {
  const user = await getCurrentUser(req);

  // The app sends no body at all to mean "everything".
  const raw = await req.json().catch(() => ({}));
  const parsed = bodySchema.safeParse(raw ?? {});
  if (!parsed.success) throw new ApiError(400, "Invalid body");
  const { ids } = parsed.data;

  const db = supabaseAdmin();
  if (ids === undefined || ids.length > 0) {
    // Only unread rows, so the time something was first read is never rewritten.
    let query = db
      .from("notifications")
      .update({ read_at: new Date().toISOString() })
      .eq("user_id", user.id)
      .is("read_at", null);
    if (ids) query = query.in("id", ids);
    const { error } = await query;
    if (error) throw new ApiError(500, error.message);
  }

  return NextResponse.json({ unreadCount: await unreadCountFor(db, user.id) });
});

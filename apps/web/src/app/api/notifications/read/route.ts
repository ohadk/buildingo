import { NextRequest, NextResponse } from "next/server";
import { z } from "zod";
import { ApiError, getCurrentUser, withErrorHandling } from "@/lib/auth/session";
import { unreadCountFor } from "@/lib/notifications-inbox";
import { supabaseAdmin } from "@/lib/supabase/admin";

const bodySchema = z.object({
  ids: z.array(z.string().uuid()).max(100).optional(),
  /** Only rows created at or before this instant (ISO 8601, UTC). */
  upTo: z.iso.datetime().optional(),
});

/**
 * POST /api/notifications/read — mark the caller's notifications as read.
 * No `ids` means all of them; an empty list means none.
 *
 * The app sends `upTo` = the `created_at` of the newest notification it is
 * showing, so that one which reached the server after its list was loaded is
 * not marked read before the person has seen it. The comparison is exact: a
 * client must send that timestamp back unrounded, or its newest row stays
 * unread.
 */
export const POST = withErrorHandling(async (req: NextRequest) => {
  const user = await getCurrentUser(req);

  // No body means "everything". A body that is there but cannot be read is a
  // client bug, and must not be taken for "everything".
  const text = await req.text();
  let raw: unknown = {};
  if (text.trim() !== "") {
    try {
      raw = JSON.parse(text);
    } catch {
      throw new ApiError(400, "Invalid body");
    }
  }
  const parsed = bodySchema.safeParse(raw ?? {});
  if (!parsed.success) throw new ApiError(400, "Invalid body");
  const { ids, upTo } = parsed.data;

  const db = supabaseAdmin();
  if (ids === undefined || ids.length > 0) {
    // Only unread rows, so the time something was first read is never rewritten.
    let query = db
      .from("notifications")
      .update({ read_at: new Date().toISOString() })
      .eq("user_id", user.id)
      .is("read_at", null);
    if (ids) query = query.in("id", ids);
    if (upTo) query = query.lte("created_at", upTo);
    const { error } = await query;
    if (error) throw new ApiError(500, error.message);
  }

  return NextResponse.json({ unreadCount: await unreadCountFor(db, user.id) });
});

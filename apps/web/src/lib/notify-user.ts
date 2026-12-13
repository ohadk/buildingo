import { env } from "@/lib/env";
import { sendWhatsApp } from "@/lib/notify";
import { decryptUserRow } from "@/lib/pii";
import { supabaseAdmin } from "@/lib/supabase/admin";

/** Kinds of notification the app understands. Plain text in the database. */
export type NotificationType = "ticket_status_changed";

export interface NotifyUserInput {
  /** The recipient. */
  userId: string;
  /** The building the notification is about; the recipient must live there. */
  buildingId: string;
  type: NotificationType;
  /** Hebrew, shown as-is by clients that do not know `type`. */
  title: string;
  body: string;
  /** Machine-readable details the app uses to localize and to navigate. */
  data?: Record<string, unknown>;
  /**
   * Finished WhatsApp message. Omit to keep this notification in-app only.
   *
   * People opted in under wording about ticket status updates
   * (`settingsWhatsappUpdatesHint` in the app). Before a new type sets this,
   * widen that wording: their consent does not cover more than it says.
   */
  whatsappText?: string;
}

/** `sendWhatsApp` has no timeout of its own; never hold a request longer. */
export const WHATSAPP_TIMEOUT_MS = 5000;

/** A provider can answer with a whole error page; a log line needs its start. */
export const WHATSAPP_REASON_MAX_LENGTH = 300;

type UserRow = Record<string, unknown>;

function isActive(user: UserRow): boolean {
  const status =
    user.account_status ?? (user.is_active === false ? "suspended" : "active");
  return status === "active" && !user.deleted_at;
}

function errorText(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

/** Provider errors can quote the recipient (`972…@c.us`); keep it out of logs. */
function redact(text: string, phone: string): string {
  const withoutPlus = phone.replace(/^\+/, "");
  return text.split(phone).join("[phone]").split(withoutPlus).join("[phone]");
}

/**
 * Provider text made fit for a log line. The number is removed before the
 * text is cut, so a number that straddles the cut cannot leave its head behind.
 */
function loggable(text: string, phone: string): string {
  const safe = redact(text, phone);
  return safe.length > WHATSAPP_REASON_MAX_LENGTH
    ? `${safe.slice(0, WHATSAPP_REASON_MAX_LENGTH)}…`
    : safe;
}

async function sendWithTimeout(phone: string, text: string) {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timedOut = new Promise<"timeout">((resolve) => {
    timer = setTimeout(() => resolve("timeout"), WHATSAPP_TIMEOUT_MS);
  });
  try {
    return await Promise.race([sendWhatsApp(phone, text), timedOut]);
  } finally {
    clearTimeout(timer);
  }
}

async function sendWhatsAppCopy(recipient: UserRow, input: NotifyUserInput) {
  const { userId, type, whatsappText } = input;
  if (!env.whatsappNotificationsEnabled) return;
  if (!whatsappText || !recipient.whatsapp_opt_in_at) return;

  const phone = decryptUserRow(recipient).phone_number;
  if (typeof phone !== "string" || !phone.startsWith("+")) {
    // They asked for WhatsApp and will not get it; say so, without the number.
    console.warn("[notifyUser] WhatsApp skipped: no usable phone number", {
      userId,
      type,
    });
    return;
  }

  try {
    const result = await sendWithTimeout(phone, whatsappText);
    if (result === "timeout") {
      console.error("[notifyUser] WhatsApp timed out", {
        userId,
        type,
        afterMs: WHATSAPP_TIMEOUT_MS,
      });
      return;
    }
    // `result.detail` names the phone number, so only the outcome is logged.
    const outcome = { userId, type, sent: result.sent, provider: result.provider };
    if (result.sent && result.provider === "waha") {
      console.log("[notifyUser] WhatsApp sent", outcome);
    } else if (result.sent) {
      // WAHA failed and sendWhatsApp fell back to Twilio, which accepts free
      // text and drops it afterwards outside WhatsApp's 24-hour window.
      console.warn(
        "[notifyUser] WhatsApp not sent by WAHA; the fallback accepted it but delivery is unlikely",
        outcome,
      );
    } else {
      // The provider's reason is what makes a failure fixable; it can quote
      // the recipient and run long, so it goes through loggable() first.
      console.warn("[notifyUser] WhatsApp not sent", {
        ...outcome,
        reason: loggable(result.detail, phone),
      });
    }
  } catch (err) {
    console.error("[notifyUser] WhatsApp failed", {
      userId,
      type,
      error: loggable(errorText(err), phone),
    });
  }
}

/**
 * Notify one person: always an in-app inbox row, plus a WhatsApp copy when
 * the server allows it and the person opted in.
 *
 * Never throws and is time-capped, so callers await it: a notification
 * problem must not fail — or hang — the action that triggered it.
 */
export async function notifyUser(input: NotifyUserInput): Promise<void> {
  const { userId, buildingId, type } = input;
  try {
    const db = supabaseAdmin();
    const { data: recipient, error: lookupError } = await db
      .from("users")
      // `*` on purpose: a missing optional column must not break the lookup.
      .select("*")
      .eq("id", userId)
      .maybeSingle();
    if (lookupError) {
      console.error("[notifyUser] recipient lookup failed", {
        userId,
        type,
        error: lookupError.message,
      });
      return;
    }
    // Someone who left the building keeps their account and their old
    // tickets, but must not hear about a building they no longer live in.
    if (!recipient || !isActive(recipient)) return;
    if (recipient.building_id !== buildingId) return;

    const { error: insertError } = await db.from("notifications").insert({
      user_id: userId,
      building_id: buildingId,
      type,
      title: input.title,
      body: input.body,
      data: input.data ?? {},
    });
    if (insertError) {
      console.error("[notifyUser] inbox insert failed", {
        userId,
        type,
        error: insertError.message,
      });
    }

    await sendWhatsAppCopy(recipient, input);
  } catch (err) {
    console.error("[notifyUser] failed", { userId, type, error: errorText(err) });
  }
}

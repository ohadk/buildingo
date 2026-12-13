import { notifyUser } from "@/lib/notify-user";
import { supabaseAdmin } from "@/lib/supabase/admin";

/** Hebrew status words, matching the labels the mobile app shows. */
const STATUS_HE: Record<string, string> = {
  open: "חדש",
  in_progress: "בטיפול",
  resolved: "טופל",
  rejected: "נדחה",
};

/** "approved" is a legacy value the app shows as the same stage as in_progress. */
function displayStatus(status: string): string {
  return status === "approved" ? "in_progress" : status;
}

/**
 * Tell a ticket's reporter that its status changed.
 *
 * Skips changes the reporter would not see as a change, tickets without a
 * reporter, and the reporter's own actions. Never throws — see notifyUser.
 */
export async function notifyTicketStatusChanged(input: {
  ticket: {
    id: string;
    building_id: string;
    title: string;
    reported_by: string | null;
  };
  previousStatus: string;
  nextStatus: string;
  /** The user who made the change. */
  actorId: string;
}): Promise<void> {
  const { ticket, actorId } = input;
  try {
    const status = displayStatus(input.nextStatus);
    if (status === displayStatus(input.previousStatus)) return;
    if (!ticket.reported_by || ticket.reported_by === actorId) return;

    const { data: building } = await supabaseAdmin()
      .from("buildings")
      .select("name")
      .eq("id", ticket.building_id)
      .maybeSingle();
    const buildingName = building?.name?.trim() || "הבניין";
    const word = STATUS_HE[status] ?? status;

    // Neutral wording on purpose: tickets opened from the building's WhatsApp
    // group by an unknown number are filed under a Vaad member, who must not
    // be told they opened it.
    await notifyUser({
      userId: ticket.reported_by,
      buildingId: ticket.building_id,
      type: "ticket_status_changed",
      title: `עדכון בקריאה: ${ticket.title}`,
      body: `הסטטוס עודכן ל״${word}״`,
      data: { ticket_id: ticket.id, ticket_title: ticket.title, status },
      whatsappText:
        `עדכון בקריאה ב־${buildingName}\n` +
        `״${ticket.title}״ — ${word}\n` +
        `פתחו את Buildingo לפרטים.`,
    });
  } catch (err) {
    console.error("[notifyTicketStatusChanged]", {
      ticketId: ticket.id,
      error: err instanceof Error ? err.message : String(err),
    });
  }
}

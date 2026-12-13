import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { PATCH } from "@/app/api/tickets/[id]/route";
import { POST as DISPATCH } from "@/app/api/tickets/[id]/dispatch/route";
import { runVendorDispatchAgent } from "@/lib/agent/dispatch";
import { sendWhatsApp } from "@/lib/notify";
import { issueTestIdToken } from "../helpers/firebase-mock";
import { invoke } from "../helpers/http";
import { memoryDb } from "../helpers/memory-db";

vi.mock("@/lib/notify", () => ({ sendWhatsApp: vi.fn() }));
vi.mock("@/lib/agent/dispatch", () => ({ runVendorDispatchAgent: vi.fn() }));

const send = vi.mocked(sendWhatsApp);
const runAgent = vi.mocked(runVendorDispatchAgent);

const BUILDING_ID = "11111111-1111-4111-8111-111111111111";
const VAAD_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const TENANT_ID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const T1 = "cccccccc-cccc-4ccc-8ccc-cccccccccccc";
const VENDOR_ID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";
const VAAD_PHONE = "+972547760683";
const TENANT_PHONE = "+972548899656";

function seedWorld(opts: {
  ticket?: Record<string, unknown>;
  tenant?: Record<string, unknown>;
} = {}) {
  const now = new Date().toISOString();
  memoryDb.seed("buildings", [
    {
      id: BUILDING_ID,
      name: "מייזנר 17",
      is_active: true,
      plan_status: "active",
      trial_ends_at: new Date(Date.now() + 30 * 86_400_000).toISOString(),
    },
  ]);
  memoryDb.seed("users", [
    {
      id: VAAD_ID,
      firebase_uid: `uid-${VAAD_PHONE}`,
      phone_number: VAAD_PHONE,
      full_name: "חבר ועד",
      role: "vaad",
      building_id: BUILDING_ID,
      onboarded_at: now,
    },
    {
      id: TENANT_ID,
      firebase_uid: `uid-${TENANT_PHONE}`,
      phone_number: TENANT_PHONE,
      full_name: "דייר",
      role: "tenant",
      building_id: BUILDING_ID,
      onboarded_at: now,
      ...opts.tenant,
    },
  ]);
  memoryDb.seed("tickets", [
    {
      id: T1,
      building_id: BUILDING_ID,
      title: "נזילה בחניון",
      description: "",
      status: "open",
      reported_by: TENANT_ID,
      agent_status: "idle",
      ...opts.ticket,
    },
  ]);
}

const asVaad = () => issueTestIdToken(VAAD_PHONE);
const asTenant = () => issueTestIdToken(TENANT_PHONE);

const patchTicket = (bearer: string, body: unknown) =>
  invoke((req) => PATCH(req, { params: Promise.resolve({ id: T1 }) }), {
    method: "PATCH",
    path: `http://localhost/api/tickets/${T1}`,
    bearer,
    body,
  });

const dispatchTicket = (bearer: string) =>
  invoke((req) => DISPATCH(req, { params: Promise.resolve({ id: T1 }) }), {
    method: "POST",
    path: `http://localhost/api/tickets/${T1}/dispatch`,
    bearer,
    body: { vendorAgentId: VENDOR_ID },
  });

const inbox = () => memoryDb.all("notifications");

describe("ticket status change → reporter notification", () => {
  beforeEach(() => {
    // The routes and notifyUser log failures; keep the test output readable.
    vi.spyOn(console, "error").mockImplementation(() => {});
    vi.spyOn(console, "warn").mockImplementation(() => {});
    vi.spyOn(console, "log").mockImplementation(() => {});
  });

  afterEach(() => {
    delete process.env.WHATSAPP_NOTIFICATIONS_ENABLED;
    delete process.env.WAHA_URL;
    delete process.env.WAHA_API_KEY;
    vi.restoreAllMocks();
  });

  it("notifies the reporter when the Vaad changes the status", async () => {
    seedWorld();

    const res = await patchTicket(asVaad(), { status: "in_progress" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(1);
    expect(inbox()[0]).toMatchObject({
      user_id: TENANT_ID,
      building_id: BUILDING_ID,
      type: "ticket_status_changed",
      title: "עדכון בקריאה: נזילה בחניון",
      body: "הסטטוס עודכן ל״בטיפול״",
      data: { ticket_id: T1, ticket_title: "נזילה בחניון", status: "in_progress" },
    });
    expect(inbox()[0].read_at ?? null).toBeNull();
  });

  it.each([
    ["open", "in_progress", "בטיפול"],
    ["open", "resolved", "טופל"],
    ["open", "rejected", "נדחה"],
    ["resolved", "open", "חדש"],
  ])("words the status %s → %s as ״%s״", async (from, to, word) => {
    seedWorld({ ticket: { status: from } });

    await patchTicket(asVaad(), { status: to });

    expect(inbox()).toHaveLength(1);
    expect(inbox()[0].body).toBe(`הסטטוס עודכן ל״${word}״`);
  });

  it("does not notify again when the same status is set twice", async () => {
    seedWorld();
    const vaad = asVaad();

    await patchTicket(vaad, { status: "in_progress" });
    await patchTicket(vaad, { status: "in_progress" });

    expect(inbox()).toHaveLength(1);
  });

  it("treats approved → in_progress as no change (the app shows one stage)", async () => {
    seedWorld({ ticket: { status: "approved" } });

    const res = await patchTicket(asVaad(), { status: "in_progress" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(0);
  });

  it("reports a legacy approved from an old client as in_progress", async () => {
    seedWorld();

    await patchTicket(asVaad(), { status: "approved" });

    expect(inbox()).toHaveLength(1);
    expect(inbox()[0].data).toMatchObject({ status: "in_progress" });
  });

  it("does not notify a Vaad member about their own action on their own ticket", async () => {
    seedWorld({ ticket: { reported_by: VAAD_ID } });

    const res = await patchTicket(asVaad(), { status: "in_progress" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(0);
  });

  it("does not notify when the reporter edits the text of their ticket", async () => {
    seedWorld();

    const res = await patchTicket(asTenant(), { title: "נזילה גדולה בחניון" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(0);
  });

  it("does not notify for a progress note alone", async () => {
    seedWorld();

    const res = await patchTicket(asVaad(), { progressNote: "הוזמן אינסטלטור" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(0);
  });

  it("does not notify for a ticket that has no reporter", async () => {
    seedWorld({ ticket: { reported_by: null } });

    const res = await patchTicket(asVaad(), { status: "in_progress" });

    expect(res.status).toBe(200);
    expect(inbox()).toHaveLength(0);
  });

  it("still changes the status when the inbox table is missing", async () => {
    seedWorld();
    memoryDb.failTable("notifications", 'relation "notifications" does not exist');

    const res = await patchTicket(asVaad(), { status: "in_progress" });

    expect(res.status).toBe(200);
    expect(memoryDb.all("tickets")[0].status).toBe("in_progress");
  });

  it("sends the WhatsApp copy with the building, the title and the status", async () => {
    process.env.WHATSAPP_NOTIFICATIONS_ENABLED = "true";
    process.env.WAHA_URL = "https://waha.test";
    process.env.WAHA_API_KEY = "test-key";
    send.mockResolvedValue({ sent: true, provider: "waha", detail: "ok" });
    seedWorld({ tenant: { whatsapp_opt_in_at: "2026-12-01T00:00:00.000Z" } });

    await patchTicket(asVaad(), { status: "resolved" });

    expect(send).toHaveBeenCalledTimes(1);
    expect(send).toHaveBeenCalledWith(
      TENANT_PHONE,
      "עדכון בקריאה ב־מייזנר 17\n״נזילה בחניון״ — טופל\nפתחו את Buildingo לפרטים.",
    );
  });

  describe("dispatch to a vendor", () => {
    function seedVendor() {
      memoryDb.seed("vendor_agents", [
        { id: VENDOR_ID, building_id: BUILDING_ID, vendor_name: "אינסטלטור", is_active: true },
      ]);
    }

    it("notifies exactly once when the agent succeeds", async () => {
      seedWorld();
      seedVendor();
      runAgent.mockResolvedValue({ channelsUsed: ["email"], agentLog: [], summary: "ok" });

      const res = await dispatchTicket(asVaad());

      expect(res.status).toBe(200);
      expect(inbox()).toHaveLength(1);
      expect(inbox()[0].data).toMatchObject({ ticket_id: T1, status: "in_progress" });
    });

    it("notifies exactly once when the agent fails", async () => {
      seedWorld();
      seedVendor();
      runAgent.mockRejectedValue(new Error("agent down"));

      const res = await dispatchTicket(asVaad());

      expect(res.status).toBe(500);
      expect(inbox()).toHaveLength(1);
    });
  });
});

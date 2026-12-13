import { inspect } from "node:util";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { sendWhatsApp } from "@/lib/notify";
import {
  notifyUser,
  WHATSAPP_REASON_MAX_LENGTH,
  WHATSAPP_TIMEOUT_MS,
  type NotifyUserInput,
} from "@/lib/notify-user";
import { userPiiStorageFields } from "@/lib/pii";
import { memoryDb } from "./helpers/memory-db";

vi.mock("@/lib/notify", () => ({ sendWhatsApp: vi.fn() }));

const send = vi.mocked(sendWhatsApp);

const B1 = "11111111-1111-1111-1111-111111111111";
const B2 = "22222222-2222-2222-2222-222222222222";
const U1 = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
const PHONE = "+972548899656";
const TEXT = "שלום";

function seedRecipient(overrides: Record<string, unknown> = {}) {
  memoryDb.seed("users", [
    {
      id: U1,
      building_id: B1,
      phone_number: PHONE,
      whatsapp_opt_in_at: "2026-12-01T00:00:00.000Z",
      ...overrides,
    },
  ]);
}

function input(overrides: Partial<NotifyUserInput> = {}): NotifyUserInput {
  return {
    userId: U1,
    buildingId: B1,
    type: "ticket_status_changed",
    title: "כותרת",
    body: "גוף",
    data: { ticket_id: "t1" },
    whatsappText: TEXT,
    ...overrides,
  };
}

const inbox = () => memoryDb.all("notifications");

describe("notifyUser", () => {
  let consoleSpies: ReturnType<typeof vi.spyOn>[];

  beforeEach(() => {
    process.env.WHATSAPP_NOTIFICATIONS_ENABLED = "true";
    process.env.WAHA_URL = "https://waha.test";
    process.env.WAHA_API_KEY = "test-key";
    send.mockResolvedValue({
      sent: true,
      provider: "waha",
      detail: `WhatsApp sent to ${PHONE}`,
    });
    consoleSpies = (["log", "info", "warn", "error"] as const).map((level) =>
      vi.spyOn(console, level).mockImplementation(() => {}),
    );
  });

  afterEach(() => {
    delete process.env.WHATSAPP_NOTIFICATIONS_ENABLED;
    delete process.env.WAHA_URL;
    delete process.env.WAHA_API_KEY;
    delete process.env.PII_SECRET_KEY;
    vi.restoreAllMocks();
  });

  /** Everything the code under test printed, with Error messages expanded. */
  const printed = () =>
    consoleSpies
      .flatMap((spy) => spy.mock.calls)
      .map((args) =>
        args.map((a) => (typeof a === "string" ? a : inspect(a, { depth: 6 }))).join(" "),
      )
      .join("\n");

  it("writes the inbox row", async () => {
    seedRecipient();
    await notifyUser(input());

    expect(inbox()).toHaveLength(1);
    expect(inbox()[0]).toMatchObject({
      user_id: U1,
      building_id: B1,
      type: "ticket_status_changed",
      title: "כותרת",
      body: "גוף",
      data: { ticket_id: "t1" },
    });
    expect(inbox()[0].read_at ?? null).toBeNull();
  });

  it("sends WhatsApp when the switch is on and the person opted in", async () => {
    seedRecipient();
    await notifyUser(input());

    expect(send).toHaveBeenCalledTimes(1);
    expect(send).toHaveBeenCalledWith(PHONE, TEXT);
  });

  it("keeps WhatsApp silent for a person who did not opt in", async () => {
    seedRecipient({ whatsapp_opt_in_at: null });
    await notifyUser(input());

    expect(inbox()).toHaveLength(1);
    expect(send).not.toHaveBeenCalled();
  });

  it("keeps WhatsApp silent while the server switch is off", async () => {
    process.env.WHATSAPP_NOTIFICATIONS_ENABLED = "false";
    seedRecipient();
    await notifyUser(input());

    expect(inbox()).toHaveLength(1);
    expect(send).not.toHaveBeenCalled();
  });

  it("keeps WhatsApp silent when the switch is on but WAHA is not configured", async () => {
    delete process.env.WAHA_URL;
    seedRecipient();
    await notifyUser(input());

    expect(inbox()).toHaveLength(1);
    expect(send).not.toHaveBeenCalled();
  });

  it("keeps WhatsApp silent when the phone is not in international form", async () => {
    seedRecipient({ phone_number: "0548899656" });
    await notifyUser(input());

    expect(inbox()).toHaveLength(1);
    expect(send).not.toHaveBeenCalled();
  });

  it("keeps WhatsApp silent when the caller gives no WhatsApp text", async () => {
    seedRecipient();
    await notifyUser(input({ whatsappText: undefined }));

    expect(inbox()).toHaveLength(1);
    expect(send).not.toHaveBeenCalled();
  });

  it("sends to the decrypted number when the phone is stored encrypted", async () => {
    process.env.PII_SECRET_KEY = Buffer.alloc(32, 7).toString("base64");
    const stored = userPiiStorageFields({ phone: PHONE });
    expect(stored.phone_number).toBeNull(); // the plain column really is empty
    seedRecipient({ ...stored });

    await notifyUser(input());

    expect(send).toHaveBeenCalledTimes(1);
    expect(send).toHaveBeenCalledWith(PHONE, TEXT);
  });

  it("resolves and keeps the inbox row when the sender rejects", async () => {
    send.mockRejectedValue(new Error("failed for 972548899656@c.us"));
    seedRecipient();

    await expect(notifyUser(input())).resolves.toBeUndefined();
    expect(inbox()).toHaveLength(1);
  });

  it("gives up on a sender that never answers after WHATSAPP_TIMEOUT_MS", async () => {
    vi.useFakeTimers();
    try {
      send.mockReturnValue(new Promise(() => {}));
      seedRecipient();

      let settled = false;
      const pending = notifyUser(input()).then(() => {
        settled = true;
      });

      await vi.advanceTimersByTimeAsync(WHATSAPP_TIMEOUT_MS - 1);
      expect(settled).toBe(false);

      await vi.advanceTimersByTimeAsync(1);
      await pending;
      expect(settled).toBe(true);
      expect(inbox()).toHaveLength(1);
    } finally {
      vi.useRealTimers();
    }
  });

  it("still attempts WhatsApp when the inbox insert fails", async () => {
    seedRecipient();
    memoryDb.failTable("notifications", 'relation "notifications" does not exist');

    await expect(notifyUser(input())).resolves.toBeUndefined();
    expect(send).toHaveBeenCalledTimes(1);
  });

  it.each([
    ["is in another building", { building_id: B2 }],
    ["moved out of the building", { building_id: null }],
    ["is suspended", { account_status: "suspended" }],
    ["deleted their account", { account_status: "deleted", deleted_at: "2026-12-01T00:00:00.000Z" }],
  ])("does nothing when the recipient %s", async (_label, overrides) => {
    seedRecipient(overrides);
    await notifyUser(input());

    expect(inbox()).toHaveLength(0);
    expect(send).not.toHaveBeenCalled();
  });

  it("does nothing for an unknown user", async () => {
    await expect(notifyUser(input())).resolves.toBeUndefined();

    expect(inbox()).toHaveLength(0);
    expect(send).not.toHaveBeenCalled();
  });

  it("logs why the provider did not send, without the phone number", async () => {
    send.mockResolvedValue({
      sent: false,
      provider: "twilio-whatsapp",
      detail: `Twilio error 400: whatsapp:${PHONE} is not reachable (63016)`,
    });
    seedRecipient();

    await notifyUser(input());

    // Whoever switches this on in production needs the reason to act on it.
    expect(printed()).toContain("63016");
    expect(printed()).not.toContain("548899656");
  });

  it.each([
    [
      "answers with a whole error page",
      (page: string) =>
        send.mockResolvedValue({ sent: false, provider: "waha", detail: page }),
    ],
    [
      "throws a whole error page",
      (page: string) => send.mockRejectedValue(new Error(page)),
    ],
  ])("logs only the start when the provider %s", async (_label, fail) => {
    fail(`WAHA sendText 502: ${"<html>".repeat(1000)}END-OF-PAGE`);
    seedRecipient();

    await notifyUser(input());

    expect(printed()).toContain("WAHA sendText 502");
    expect(printed()).not.toContain("END-OF-PAGE");
  });

  it("does not leave half a phone number where the logged reason is cut", async () => {
    // The number starts just before the cut; cutting first would keep its head.
    const beforeCut = "x".repeat(WHATSAPP_REASON_MAX_LENGTH - 8);
    send.mockResolvedValue({
      sent: false,
      provider: "waha",
      detail: `${beforeCut}${PHONE} is not on WhatsApp`,
    });
    seedRecipient();

    await notifyUser(input());

    expect(printed()).toContain(beforeCut);
    expect(printed()).not.toContain("97254");
  });

  it("says so when an opted-in person has no usable phone number", async () => {
    seedRecipient({ phone_number: "0548899656" });

    await notifyUser(input());

    const [, , warn] = consoleSpies;
    expect(send).not.toHaveBeenCalled();
    expect(warn).toHaveBeenCalledTimes(1);
    expect(printed()).toContain(U1);
    expect(printed()).not.toContain("548899656");
  });

  it("warns, and does not report success, when Twilio carried the message", async () => {
    // WAHA failed and sendWhatsApp fell back. Twilio accepts free text and
    // drops it later, so "sent" from Twilio is not a delivery.
    send.mockResolvedValue({
      sent: true,
      provider: "twilio-whatsapp",
      detail: `WhatsApp sent to ${PHONE}`,
    });
    seedRecipient();

    await notifyUser(input());

    const [log, , warn] = consoleSpies;
    expect(log).not.toHaveBeenCalled();
    expect(warn).toHaveBeenCalledTimes(1);
    expect(printed()).toContain("twilio-whatsapp");
    expect(printed()).not.toContain("548899656");
  });

  it("never prints the phone number, on success or on failure", async () => {
    // 1. Success — the provider's own detail text contains the number.
    seedRecipient();
    await notifyUser(input());

    // 2. The sender fails with the number inside the error message.
    send.mockRejectedValueOnce(new Error("failed for 972548899656@c.us"));
    await notifyUser(input());

    // 3. The inbox insert fails.
    memoryDb.failTable("notifications", "boom");
    await notifyUser(input());

    expect(send).toHaveBeenCalledTimes(3);
    expect(printed()).not.toContain("548899656");
    // The failures were reported, and say who they were about.
    expect(printed()).toContain(U1);
  });
});

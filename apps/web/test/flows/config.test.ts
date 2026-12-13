import { afterEach, describe, expect, it } from "vitest";
import { GET } from "@/app/api/config/route";

describe("GET /api/config — WhatsApp notifications switch", () => {
  afterEach(() => {
    delete process.env.WHATSAPP_NOTIFICATIONS_ENABLED;
  });

  it.each([
    [undefined, false],
    ["", false],
    ["false", false],
    ["1", false],
    ["yes", false],
    ["true", true],
    ["TRUE", true],
    [" true ", true],
  ])("WHATSAPP_NOTIFICATIONS_ENABLED=%j → %s", async (value, expected) => {
    if (value !== undefined) process.env.WHATSAPP_NOTIFICATIONS_ENABLED = value;
    const json = await (await GET()).json();
    expect(json.whatsappNotificationsEnabled).toBe(expected);
  });

  it("keeps the existing fields", async () => {
    const json = await (await GET()).json();
    expect(Object.keys(json)).toEqual(
      expect.arrayContaining([
        "supabaseUrl",
        "supabasePublishableKey",
        "realtimeEnabled",
        "publicWebUrl",
        "appDownloadUrl",
      ]),
    );
  });
});

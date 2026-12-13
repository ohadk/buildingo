import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { GET } from "@/app/api/config/route";

const SENDER_VARS = [
  "WAHA_URL",
  "WAHA_API_KEY",
  "TWILIO_ACCOUNT_SID",
  "TWILIO_AUTH_TOKEN",
  "TWILIO_WHATSAPP_FROM",
] as const;

async function whatsappEnabled() {
  const json = await (await GET()).json();
  return json.whatsappNotificationsEnabled;
}

describe("GET /api/config — WhatsApp notifications switch", () => {
  beforeEach(() => {
    // A server that can deliver free-text WhatsApp, so only the switch decides.
    process.env.WAHA_URL = "https://waha.test";
    process.env.WAHA_API_KEY = "test-key";
  });

  afterEach(() => {
    delete process.env.WHATSAPP_NOTIFICATIONS_ENABLED;
    for (const name of SENDER_VARS) delete process.env[name];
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
    expect(await whatsappEnabled()).toBe(expected);
  });

  // Only WAHA delivers free text. Twilio accepts it and drops it later, so a
  // server without WAHA must not show people a toggle it cannot honour.
  it.each([
    ["no WAHA address", { WAHA_API_KEY: "test-key" }],
    ["no WAHA key", { WAHA_URL: "https://waha.test" }],
    [
      "Twilio but no WAHA",
      {
        TWILIO_ACCOUNT_SID: "AC00000000000000000000000000000000",
        TWILIO_AUTH_TOKEN: "test-token",
        TWILIO_WHATSAPP_FROM: "+15550000000",
      },
    ],
  ])("stays off with the switch on but %s", async (_label, senders) => {
    for (const name of SENDER_VARS) delete process.env[name];
    Object.assign(process.env, senders);
    process.env.WHATSAPP_NOTIFICATIONS_ENABLED = "true";

    expect(await whatsappEnabled()).toBe(false);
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

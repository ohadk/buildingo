import { describe, expect, it } from "vitest";
import { PATCH } from "@/app/api/auth/me/route";
import { issueTestIdToken } from "../helpers/firebase-mock";
import { invoke } from "../helpers/http";
import { memoryDb } from "../helpers/memory-db";

const BUILDING_ID = "11111111-1111-4111-8111-111111111111";
const USER_ID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const PHONE = "+972548899656";
const EARLIER = "2026-12-01T00:00:00.000Z";

function seedUser(overrides: Record<string, unknown> = {}) {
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
      id: USER_ID,
      firebase_uid: `uid-${PHONE}`,
      phone_number: PHONE,
      full_name: "דייר",
      building_id: BUILDING_ID,
      onboarded_at: new Date().toISOString(),
      ...overrides,
    },
  ]);
}

const patchMe = (body: unknown, opts: { signedIn: boolean } = { signedIn: true }) =>
  invoke(PATCH, {
    method: "PATCH",
    path: "http://localhost/api/auth/me",
    bearer: opts.signedIn ? issueTestIdToken(PHONE) : undefined,
    body,
  });

const stored = () => memoryDb.all("users")[0];

describe("PATCH /api/auth/me — WhatsApp notifications opt-in", () => {
  it("records when the user turned it on", async () => {
    seedUser();
    const before = Date.now();

    const res = await patchMe({ whatsappNotifications: true });

    expect(res.status).toBe(200);
    const optedInAt = Date.parse(res.json.user.whatsapp_opt_in_at);
    expect(optedInAt).toBeGreaterThanOrEqual(before);
    expect(optedInAt).toBeLessThanOrEqual(Date.now());
    expect(stored().whatsapp_opt_in_at).toBe(res.json.user.whatsapp_opt_in_at);
  });

  it("keeps the first opt-in time when turned on again", async () => {
    seedUser({ whatsapp_opt_in_at: EARLIER });

    const res = await patchMe({ whatsappNotifications: true });

    expect(res.status).toBe(200);
    expect(res.json.user.whatsapp_opt_in_at).toBe(EARLIER);
    expect(stored().whatsapp_opt_in_at).toBe(EARLIER);
  });

  it("clears the opt-in when turned off", async () => {
    seedUser({ whatsapp_opt_in_at: EARLIER });

    const res = await patchMe({ whatsappNotifications: false });

    expect(res.status).toBe(200);
    expect(res.json.user.whatsapp_opt_in_at).toBeNull();
    expect(stored().whatsapp_opt_in_at).toBeNull();
  });

  it("works while the server switch is off", async () => {
    delete process.env.WHATSAPP_NOTIFICATIONS_ENABLED;
    seedUser();

    const res = await patchMe({ whatsappNotifications: true });

    expect(res.status).toBe(200);
    expect(stored().whatsapp_opt_in_at).toEqual(expect.any(String));
  });

  it("can be combined with a profile change", async () => {
    seedUser();

    const res = await patchMe({ fullName: "דנה לוי", whatsappNotifications: true });

    expect(res.status).toBe(200);
    expect(res.json.user.full_name).toBe("דנה לוי");
    expect(res.json.user.whatsapp_opt_in_at).toEqual(expect.any(String));
  });

  it("still rejects an empty change", async () => {
    seedUser();

    const res = await patchMe({});

    expect(res.status).toBe(400);
    expect(res.json.error).toBe("Nothing to update");
  });

  it("requires sign-in", async () => {
    seedUser();

    const res = await patchMe({ whatsappNotifications: true }, { signedIn: false });

    expect(res.status).toBe(401);
    expect(stored().whatsapp_opt_in_at ?? null).toBeNull();
  });
});

import { NextRequest } from "next/server";
import { describe, expect, it } from "vitest";
import { GET } from "@/app/api/notifications/route";
import { POST as READ } from "@/app/api/notifications/read/route";
import { issueTestIdToken } from "../helpers/firebase-mock";
import { invoke } from "../helpers/http";
import { memoryDb } from "../helpers/memory-db";

const BUILDING_ID = "11111111-1111-4111-8111-111111111111";
const USER_A = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const USER_B = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const PHONE_A = "+972548899656";
const PHONE_B = "+972547760683";
const N1 = "00000000-0000-4000-8000-000000000001";
const N2 = "00000000-0000-4000-8000-000000000002";
const N3 = "00000000-0000-4000-8000-000000000003";
const N4 = "00000000-0000-4000-8000-000000000004";
const N3_READ_AT = "2026-12-01T09:30:00.000Z";

function notification(id: string, userId: string, createdAt: string, extra = {}) {
  return {
    id,
    user_id: userId,
    building_id: BUILDING_ID,
    type: "ticket_status_changed",
    title: `כותרת ${id.slice(-1)}`,
    body: "גוף",
    data: { ticket_id: "t1" },
    read_at: null,
    created_at: createdAt,
    ...extra,
  };
}

function seedWorld() {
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
      id: USER_A,
      firebase_uid: `uid-${PHONE_A}`,
      phone_number: PHONE_A,
      building_id: BUILDING_ID,
      onboarded_at: now,
    },
    {
      id: USER_B,
      firebase_uid: `uid-${PHONE_B}`,
      phone_number: PHONE_B,
      building_id: BUILDING_ID,
      onboarded_at: now,
    },
  ]);
  memoryDb.seed("notifications", [
    notification(N1, USER_A, "2026-12-01T10:00:00.000Z"),
    notification(N2, USER_A, "2026-12-01T11:00:00.000Z"),
    notification(N3, USER_A, "2026-12-01T09:00:00.000Z", { read_at: N3_READ_AT }),
    notification(N4, USER_B, "2026-12-01T12:00:00.000Z"),
  ]);
}

const asA = () => issueTestIdToken(PHONE_A);

const list = (bearer?: string) =>
  invoke(GET, { path: "http://localhost/api/notifications", bearer });

const markRead = (bearer: string | undefined, body?: unknown) =>
  invoke(READ, {
    method: "POST",
    path: "http://localhost/api/notifications/read",
    bearer,
    body,
  });

const readAtOf = (id: string) =>
  memoryDb.all("notifications").find((n) => n.id === id)?.read_at ?? null;

describe("GET /api/notifications", () => {
  it("returns the caller's notifications, newest first, with the unread count", async () => {
    seedWorld();

    const res = await list(asA());

    expect(res.status).toBe(200);
    expect(res.json.notifications.map((n: { id: string }) => n.id)).toEqual([N2, N1, N3]);
    expect(res.json.unreadCount).toBe(2);
    expect(res.json.notifications[0]).toMatchObject({
      id: N2,
      type: "ticket_status_changed",
      title: "כותרת 2",
      body: "גוף",
      data: { ticket_id: "t1" },
      read_at: null,
      created_at: "2026-12-01T11:00:00.000Z",
    });
  });

  it("bounds the list at 50 rows and the unread count at 100", async () => {
    seedWorld();
    memoryDb.seed(
      "notifications",
      Array.from({ length: 120 }, (_, i) =>
        notification(crypto.randomUUID(), USER_A, `2026-12-02T00:00:${String(i % 60).padStart(2, "0")}.000Z`),
      ),
    );

    const res = await list(asA());

    expect(res.json.notifications).toHaveLength(50);
    expect(res.json.unreadCount).toBe(100);
  });

  it("requires sign-in", async () => {
    seedWorld();
    expect((await list()).status).toBe(401);
  });
});

describe("POST /api/notifications/read", () => {
  it("marks all of the caller's unread rows when no ids are given", async () => {
    seedWorld();

    const res = await markRead(asA(), {});

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 0 });
    expect(readAtOf(N1)).not.toBeNull();
    expect(readAtOf(N2)).not.toBeNull();
    // The first read time is history; reading again must not rewrite it.
    expect(readAtOf(N3)).toBe(N3_READ_AT);
    // Someone else's row is untouched.
    expect(readAtOf(N4)).toBeNull();
  });

  it("treats a request without a body as mark-all", async () => {
    seedWorld();

    const res = await markRead(asA());

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 0 });
  });

  it("marks only the listed rows", async () => {
    seedWorld();

    const res = await markRead(asA(), { ids: [N1] });

    expect(res.json).toEqual({ unreadCount: 1 });
    expect(readAtOf(N1)).not.toBeNull();
    expect(readAtOf(N2)).toBeNull();
  });

  it("marks only what existed at upTo, so a later arrival stays unread", async () => {
    seedWorld();

    // The app loaded its list when N1 (10:00) was the newest; N2 came at 11:00.
    const res = await markRead(asA(), { upTo: "2026-12-01T10:00:00.000Z" });

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 1 });
    expect(readAtOf(N1)).not.toBeNull();
    expect(readAtOf(N2)).toBeNull();
  });

  it("accepts the microsecond timestamps the mobile app sends", async () => {
    seedWorld();

    const res = await markRead(asA(), { upTo: "2026-12-01T11:00:00.000000Z" });

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 0 });
  });

  it("answers 400 for an upTo that is not a timestamp", async () => {
    seedWorld();

    const res = await markRead(asA(), { upTo: "yesterday" });

    expect(res.status).toBe(400);
    expect(readAtOf(N1)).toBeNull();
  });

  it("ignores ids that belong to someone else", async () => {
    seedWorld();

    const res = await markRead(asA(), { ids: [N4] });

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 2 });
    expect(readAtOf(N4)).toBeNull();
  });

  it("marks nothing for an empty id list", async () => {
    seedWorld();

    const res = await markRead(asA(), { ids: [] });

    expect(res.status).toBe(200);
    expect(res.json).toEqual({ unreadCount: 2 });
    expect(readAtOf(N1)).toBeNull();
    expect(readAtOf(N2)).toBeNull();
  });

  it("answers 400 for a malformed body", async () => {
    seedWorld();

    const res = await markRead(asA(), { ids: ["nope"] });

    expect(res.status).toBe(400);
    expect(readAtOf(N1)).toBeNull();
  });

  it("answers 400, and marks nothing, for a body that is not JSON", async () => {
    seedWorld();

    // Sent raw: the shared helper always produces valid JSON.
    const res = await READ(
      new NextRequest("http://localhost/api/notifications/read", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${asA()}`,
          "Content-Type": "application/json",
        },
        body: '{"upTo": "2026-12-01T10:00',
      }),
    );

    expect(res.status).toBe(400);
    expect(readAtOf(N1)).toBeNull();
    expect(readAtOf(N2)).toBeNull();
  });

  it("requires sign-in", async () => {
    seedWorld();
    expect((await markRead(undefined, {})).status).toBe(401);
    expect(readAtOf(N1)).toBeNull();
  });
});

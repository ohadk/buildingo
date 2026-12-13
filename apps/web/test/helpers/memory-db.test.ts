import { describe, expect, it } from "vitest";
import { memoryDb } from "./memory-db";

const ids = (result: { data: unknown }) =>
  (result.data as { id: string }[]).map((row) => row.id);

function seedThings() {
  memoryDb.seed("things", [
    { id: "a", s: "x" },
    { id: "b", s: "y" },
    { id: "c", s: null },
    { id: "d" },
  ]);
}

describe("in-memory database fake", () => {
  it("neq drops equal values and NULLs, like Postgres", async () => {
    seedThings();
    const result = await memoryDb.client().from("things").select("*").neq("s", "x");
    expect(ids(result)).toEqual(["b"]);
  });

  it("is(null) matches null and missing columns", async () => {
    seedThings();
    const result = await memoryDb.client().from("things").select("*").is("s", null);
    expect(ids(result)).toEqual(["c", "d"]);
  });

  it("compares timestamps as times, not as text", async () => {
    memoryDb.seed("events", [
      { id: "early", at: "2026-12-01T10:00:00.000Z" },
      { id: "same", at: "2026-12-01T11:00:00.000Z" },
      { id: "late", at: "2026-12-01T12:00:00+00:00" },
    ]);
    // Same instant as "same", written with microseconds as Dart does.
    const cutoff = "2026-12-01T11:00:00.000000Z";

    const upTo = await memoryDb.client().from("events").select("*").lte("at", cutoff);
    const after = await memoryDb.client().from("events").select("*").gt("at", cutoff);

    expect(ids(upTo)).toEqual(["early", "same"]);
    expect(ids(after)).toEqual(["late"]);
  });

  it("seeded and inserted users get account_status active and deleted_at null", async () => {
    memoryDb.seed("users", [{ id: "seeded" }]);
    await memoryDb.client().from("users").insert({ id: "inserted" });

    const users = memoryDb.all("users");
    expect(users).toHaveLength(2);
    for (const user of users) {
      expect(user.account_status).toBe("active");
      expect(user.deleted_at).toBeNull();
    }
  });

  it("keeps explicit values over the user defaults", async () => {
    memoryDb.seed("users", [{ id: "gone", account_status: "deleted", deleted_at: "2026-12-01T00:00:00.000Z" }]);
    const [user] = memoryDb.all("users");
    expect(user.account_status).toBe("deleted");
    expect(user.deleted_at).toBe("2026-12-01T00:00:00.000Z");
  });

  it("failTable makes every query on that table return the error until reset", async () => {
    memoryDb.failTable("things", "boom");
    expect((await memoryDb.client().from("things").select("*")).error).toEqual({ message: "boom" });
    expect((await memoryDb.client().from("things").insert({ id: "z" })).error).toEqual({
      message: "boom",
    });

    memoryDb.reset();
    expect((await memoryDb.client().from("things").select("*")).error).toBeNull();
  });
});

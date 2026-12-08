import { createClient } from "@supabase/supabase-js";
import { afterAll, beforeEach, describe, expect, it, vi } from "vite-plus/test";
import { LocalDate } from "../core/localDate";
import { HOUSEHOLD, MEMBER, OTHER, STAMP } from "../test/rows";
import { DataFailure } from "./dataError";
import { createDataService, equals, onOrAfter, onOrBefore, oneOf } from "./dataService";
import { dayEntry } from "./entryBuilder";
import { decodeEntity } from "./models";
import type { LedgerRecord } from "./records";
import { ENTRY, HOUSEHOLD as HOUSEHOLD_TABLE, LEDGER, SETTLEMENT } from "./tables";

const URL_BASE = "https://example.supabase.co";
const NOW = new Date(Date.UTC(2026, 11, 8, 10, 0, 0, 123));
const NOW_TEXT = "2026-12-08T10:00:00.123Z";
const ENTITY_ID = "1e2d3c4b-5a69-4788-9a0b-1c2d3e4f5a6b";
const ACCOUNT = "2f3e4d5c-6b7a-4899-8a1b-2c3d4e5f6a7b";
const d = (text: string) => LocalDate.parse(text)!;

interface Sent {
  readonly method: string;
  readonly url: URL;
  readonly headers: Headers;
  readonly body: unknown;
}

let sent: Sent[] = [];
let reply: (request: Sent) => Response = () => json([]);
/** Every request any test made, to check none was a DELETE. */
const everyMethod: string[] = [];

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const fakeFetch = (input: RequestInfo | URL, init?: RequestInit) => {
  const request: Sent = {
    method: init?.method ?? "GET",
    url: new URL(input instanceof Request ? input.url : input.toString()),
    headers: new Headers(init?.headers),
    body: typeof init?.body === "string" ? JSON.parse(init.body) : null,
  };
  sent.push(request);
  everyMethod.push(request.method);
  return Promise.resolve(reply(request));
};

const client = createClient(URL_BASE, "anon-key", {
  auth: { persistSession: false, autoRefreshToken: false },
  global: { fetch: fakeFetch },
});

let online = true;
const service = createDataService({
  client,
  member: { id: MEMBER, householdId: HOUSEHOLD },
  now: () => NOW,
  isOnline: () => online,
});

const entity = decodeEntity({
  id: ENTITY_ID,
  household_id: HOUSEHOLD,
  name: "Milk",
  type: "delivery",
  billing: "per_unit",
  category_id: null,
  unit: "litre",
  unit_scale: 1000,
  default_qty: 1000,
  prorate: false,
  status: "active",
  ends_on: null,
  default_account_id: null,
  meta: {},
  updated_by: null,
  client_updated_at: null,
  deleted_at: null,
});
const entry = dayEntry({ entity, date: d("2026-12-08"), status: "done", rates: [] });

/** The row as the server would return it. */
const stored = (body: Record<string, unknown>) => ({ ...body, client_updated_at: STAMP });

beforeEach(() => {
  sent = [];
  online = true;
  reply = (request) =>
    json(Array.isArray(request.body) ? request.body : [stored(request.body as never)]);
});

afterAll(() => {
  expect(everyMethod).not.toContain("DELETE");
});

const prefer = (request: Sent) =>
  (request.headers.get("Prefer") ?? "")
    .split(",")
    .map((part) => part.trim())
    .filter((part) => part !== "")
    .sort();

describe("stamp", () => {
  it("sets the household, the member and the time, and nothing else", () => {
    const other = { ...entry, householdId: OTHER, updatedBy: OTHER };
    expect(service.stamp(other)).toEqual({
      ...entry,
      householdId: HOUSEHOLD,
      updatedBy: MEMBER,
      clientUpdatedAt: NOW,
    });
  });
});

describe("save", () => {
  it("upserts on id, stamped, and returns the stored row", async () => {
    const saved = await service.save(ENTRY, entry);
    expect(sent).toHaveLength(1);
    const [request] = sent;
    expect(request?.method).toBe("POST");
    expect(request?.url.pathname).toBe("/rest/v1/entry");
    expect(request?.url.searchParams.get("on_conflict")).toBe("id");
    expect(request?.url.searchParams.get("select")?.replace(/\s/g, "")).toBe(
      ENTRY.columns.replace(/\s/g, ""),
    );
    expect(prefer(request!)).toEqual(["resolution=merge-duplicates", "return=representation"]);
    expect(request?.body).toMatchObject({
      id: entry.id,
      household_id: HOUSEHOLD,
      updated_by: MEMBER,
      client_updated_at: NOW_TEXT,
      deleted_at: null,
      note: null,
    });
    expect(saved?.id).toBe(entry.id);
    expect(saved?.clientUpdatedAt?.toISOString()).toBe("2026-12-08T10:15:30.123Z");
  });

  it("returns null when the server kept a newer edit", async () => {
    reply = () => json([]);
    expect(await service.save(ENTRY, entry)).toBeNull();
  });

  it("never sends the fields a settlement's server freezes", async () => {
    reply = (request) =>
      json([
        stored({
          ...(request.body as object),
          amount_due_paise: 100,
          settled_at: STAMP,
          settled_by: MEMBER,
        }),
      ]);
    const settlement = await service.save(SETTLEMENT, {
      id: OTHER,
      householdId: HOUSEHOLD,
      entityId: ENTITY_ID,
      month: d("2026-12-01"),
      status: "settled",
      amountDuePaise: 5,
      settledAt: null,
      settledBy: null,
      updatedBy: null,
      clientUpdatedAt: null,
      deletedAt: null,
    });
    expect(Object.keys(sent[0]?.body as object)).not.toContain("amount_due_paise");
    expect(settlement?.amountDuePaise).toBe(100);
  });
});

describe("softDelete", () => {
  it("saves with deleted_at set", async () => {
    await service.softDelete(ENTRY, entry);
    expect(sent[0]?.method).toBe("POST");
    expect(sent[0]?.body).toMatchObject({ deleted_at: NOW_TEXT, client_updated_at: NOW_TEXT });
  });
});

describe("insertIfMissing", () => {
  it("ignores duplicates and asks for nothing back", async () => {
    reply = () => new Response(null, { status: 201 });
    await service.insertIfMissing(ENTRY, entry);
    expect(sent[0]?.url.searchParams.get("on_conflict")).toBe("id");
    expect(sent[0]?.url.searchParams.has("select")).toBe(false);
    // No `return=` at all is PostgREST's `return=minimal`.
    expect(prefer(sent[0]!)).toEqual(["resolution=ignore-duplicates"]);
    expect(sent[0]?.body).toMatchObject({ updated_by: MEMBER, client_updated_at: NOW_TEXT });
  });
});

describe("insert", () => {
  const leg = (amountPaise: number): LedgerRecord => ({
    id: crypto.randomUUID(),
    householdId: OTHER,
    date: d("2026-12-08"),
    kind: "transfer",
    amountPaise,
    accountId: ACCOUNT,
    memberId: MEMBER,
    categoryId: null,
    entityId: null,
    settlementId: null,
    entryId: null,
    note: null,
    reversesId: null,
    transferGroupId: OTHER,
    createdAt: null,
    createdBy: null,
  });

  it("sends every row in one request, with the household and no audit columns", async () => {
    reply = (request) =>
      json(
        (request.body as object[]).map((row) => ({
          category_id: null,
          entity_id: null,
          settlement_id: null,
          entry_id: null,
          note: null,
          reverses_id: null,
          created_at: STAMP,
          created_by: MEMBER,
          ...row,
        })),
        201,
      );
    const rows = await service.insert(LEDGER, [leg(-500), leg(500)]);
    expect(sent).toHaveLength(1);
    expect(sent[0]?.method).toBe("POST");
    expect(sent[0]?.url.searchParams.has("on_conflict")).toBe(false);
    expect(prefer(sent[0]!)).toContain("return=representation");
    const body = sent[0]?.body as Record<string, unknown>[];
    expect(body).toHaveLength(2);
    expect(body.map((row) => row.household_id)).toEqual([HOUSEHOLD, HOUSEHOLD]);
    expect(body[0]).not.toHaveProperty("updated_by");
    expect(body[0]).not.toHaveProperty("client_updated_at");
    expect(rows.map((row) => row.amountPaise)).toEqual([-500, 500]);
  });
});

describe("rows", () => {
  it("reads the household's live rows, narrowed and ordered, decoded", async () => {
    reply = () => json([]);
    await service.rows(ENTRY, {
      filters: [
        onOrAfter("date", d("2026-12-01")),
        onOrBefore("date", d("2026-12-31")),
        equals("entity_id", ENTITY_ID),
        oneOf("status", ["done", "absent"]),
      ],
      orderBy: "date",
    });
    const url = sent[0]!.url;
    expect(sent[0]?.method).toBe("GET");
    expect(url.searchParams.get("household_id")).toBe(`eq.${HOUSEHOLD}`);
    expect(url.searchParams.get("deleted_at")).toBe("is.null");
    expect(url.searchParams.getAll("date")).toEqual(["gte.2026-12-01", "lte.2026-12-31"]);
    expect(url.searchParams.get("entity_id")).toBe(`eq.${ENTITY_ID}`);
    expect(url.searchParams.get("status")).toBe("in.(done,absent)");
    expect(url.searchParams.get("order")).toBe("date.asc");
  });

  it("orders by created_at unless told, and keeps deleted rows only when asked", async () => {
    reply = () => json([]);
    await service.rows(ENTRY, { withDeleted: true });
    expect(sent[0]?.url.searchParams.has("deleted_at")).toBe(false);
    expect(sent[0]?.url.searchParams.get("order")).toBe("created_at.asc");
    await service.rows(LEDGER);
    expect(sent[1]?.url.searchParams.has("deleted_at")).toBe(false);
  });

  it("reads the household itself by id", async () => {
    reply = () => json([{ id: HOUSEHOLD, name: "Test Home" }]);
    expect(await service.rows(HOUSEHOLD_TABLE)).toEqual([{ id: HOUSEHOLD, name: "Test Home" }]);
    expect(sent[0]?.url.searchParams.get("id")).toBe(`eq.${HOUSEHOLD}`);
    expect(sent[0]?.url.searchParams.has("household_id")).toBe(false);
  });

  it("works offline-first: reads still go out, so the cache layer decides", async () => {
    online = false;
    reply = () => json([]);
    await service.rows(ENTRY);
    expect(sent).toHaveLength(1);
  });
});

describe("call and exists", () => {
  it("calls a function with its parameters", async () => {
    reply = () => json(null);
    await service.call("recalculate_month", { p_entity: ENTITY_ID, p_month: "2026-12-01" });
    expect(sent[0]?.method).toBe("POST");
    expect(sent[0]?.url.pathname).toBe("/rest/v1/rpc/recalculate_month");
    expect(sent[0]?.body).toEqual({ p_entity: ENTITY_ID, p_month: "2026-12-01" });
  });

  it("asks for a count only", async () => {
    reply = () => new Response(null, { status: 200, headers: { "Content-Range": "*/3" } });
    expect(await service.exists("ledger", "account_id", ACCOUNT)).toBe(true);
    expect(sent[0]?.method).toBe("HEAD");
    expect(prefer(sent[0]!)).toEqual(["count=exact"]);
    expect(sent[0]?.url.searchParams.get("household_id")).toBe(`eq.${HOUSEHOLD}`);
    expect(sent[0]?.url.searchParams.get("account_id")).toBe(`eq.${ACCOUNT}`);
    reply = () => new Response(null, { status: 200, headers: { "Content-Range": "*/0" } });
    expect(await service.exists("ledger", "account_id", ACCOUNT)).toBe(false);
  });
});

describe("failures", () => {
  async function failure(promise: Promise<unknown>) {
    try {
      await promise;
    } catch (error) {
      expect(error).toBeInstanceOf(DataFailure);
      return (error as DataFailure).error;
    }
    throw new Error("expected a failure");
  }

  it("refuses every write offline, before any request", async () => {
    online = false;
    const offline = { kind: "offline" };
    expect(await failure(service.save(ENTRY, entry))).toEqual(offline);
    expect(await failure(service.softDelete(ENTRY, entry))).toEqual(offline);
    expect(await failure(service.insertIfMissing(ENTRY, entry))).toEqual(offline);
    expect(await failure(service.insert(ENTRY, [entry]))).toEqual(offline);
    expect(await failure(service.call("f", {}))).toEqual(offline);
    expect(sent).toHaveLength(0);
  });

  it("passes on the server's rule message", async () => {
    const message = "This month is settled. Unlock it to change its entries.";
    reply = () => json({ code: "23514", message, details: null, hint: null }, 400);
    expect(await failure(service.save(ENTRY, entry))).toEqual({ kind: "refused", message });
  });

  it("maps a lost connection to offline and an expired token to sessionExpired", async () => {
    reply = () => {
      throw new TypeError("Failed to fetch");
    };
    expect(await failure(service.save(ENTRY, entry))).toEqual({ kind: "offline" });
    expect(sent).toHaveLength(1);
    // postgrest-js retries a read three times (1 s, 2 s, 4 s) before giving up.
    vi.useFakeTimers();
    try {
      const read = failure(service.rows(ENTRY));
      await vi.runAllTimersAsync();
      expect(await read).toEqual({ kind: "offline" });
      expect(sent).toHaveLength(5);
    } finally {
      vi.useRealTimers();
    }
    reply = () => json({ code: "PGRST303", message: "JWT expired" }, 401);
    expect(await failure(service.rows(ENTRY))).toEqual({ kind: "sessionExpired" });
  });

  it("refuses a row it can't read, naming the column", async () => {
    reply = () => json([{ ...stored({}), id: OTHER }]);
    const error = await failure(service.rows(ENTRY));
    expect(error).toEqual({ kind: "server", detail: "entry.entity_id is not readable" });
  });
});

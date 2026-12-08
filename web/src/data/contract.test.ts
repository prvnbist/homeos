// Contract tests: the data service against the hosted dev project, for what mocks can't
// show (row-level security, `skip_stale_update`, the settled-month guard, error codes).
// Opt-in: they run only with HOMEOS_E2E_USERNAME and HOMEOS_E2E_CODE set on the command
// line, as a member of the test household ("Test Home"), and refuse any other household.
// Everything they write belongs to a throwaway entity, soft-deleted at the end; the test
// household's reset script removes it for good.
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { QueryClient } from "@tanstack/react-query";
import { afterAll, beforeAll, describe, expect, it } from "vite-plus/test";
import { createLoginApi } from "../auth/loginApi";
import { LocalDate } from "../core/localDate";
import { readSupabaseConfig } from "./config";
import { DataFailure, type DataError } from "./dataError";
import { createDataService, equals, type DataService } from "./dataService";
import { dayEntry } from "./entryBuilder";
import type { EntityRecord } from "./models";
import { monthWrites } from "./month";
import { newRate, newSettlement, type RateRecord, type SettlementRecord } from "./records";
import { ENTITY, ENTRY, HOUSEHOLD, RATE, SETTLEMENT } from "./tables";

const env = (globalThis as { process?: { env: Record<string, string | undefined> } }).process?.env;
const username = env?.HOMEOS_E2E_USERNAME;
const code = env?.HOMEOS_E2E_CODE;
const TEST_HOUSEHOLD_NAME = "Test Home";

const d = (text: string) => LocalDate.parse(text)!;
/** A past month, so nothing the members log today is touched. */
const MONTH = d("2026-11-01");

async function failure(promise: Promise<unknown>): Promise<DataError> {
  try {
    await promise;
  } catch (error) {
    if (error instanceof DataFailure) return error.error;
    throw error;
  }
  throw new Error("expected the server to refuse");
}

describe.skipIf(!username || !code)("contract with the dev project", () => {
  let client: SupabaseClient;
  let service: DataService;
  let entity: EntityRecord;
  let rate: RateRecord;
  let settlement: SettlementRecord | null = null;

  beforeAll(async () => {
    const config = readSupabaseConfig(import.meta.env);
    const login = await createLoginApi({
      endpoint: config.loginEndpoint,
      anonKey: config.anonKey,
    }).login(username!, code!);
    client = createClient(config.url, config.anonKey, {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
    const { error } = await client.auth.setSession({
      access_token: login.accessToken,
      refresh_token: login.refreshToken,
    });
    if (error) throw new Error("Could not start the session");
    service = createDataService({ client, member: login.member, isOnline: () => true });

    const [household] = await service.rows(HOUSEHOLD);
    if (household?.name !== TEST_HOUSEHOLD_NAME) {
      throw new Error(`Contract tests run only as a member of "${TEST_HOUSEHOLD_NAME}"`);
    }

    entity = (await service.save(ENTITY, {
      id: crypto.randomUUID(),
      householdId: login.member.householdId,
      name: "Contract test milk",
      type: "delivery",
      billing: "per_unit",
      categoryId: null,
      unit: "litre",
      unitScale: 1000,
      defaultQty: 1000,
      prorate: false,
      status: "active",
      endsOn: null,
      defaultAccountId: null,
      meta: {},
      updatedBy: null,
      clientUpdatedAt: null,
      deletedAt: null,
    }))!;
    rate = (await service.save(
      RATE,
      newRate({
        entityId: entity.id,
        householdId: entity.householdId,
        ratePaise: 6000,
        effectiveFrom: MONTH,
      }),
    ))!;
  }, 30_000);

  afterAll(async () => {
    if (!service) return;
    // Unlock first: the month's rows can't change while it's settled.
    if (settlement) {
      const open = await service.save(SETTLEMENT, { ...settlement, status: "open" as const });
      if (open) await service.softDelete(SETTLEMENT, open);
    }
    if (rate) await service.softDelete(RATE, rate);
    if (entity) await service.softDelete(ENTITY, entity);
    await client.auth.signOut({ scope: "local" });
  }, 30_000);

  it("stores a day entry on its fixed id, priced by the server, and reads it back", async () => {
    const entry = dayEntry({
      entity,
      date: d("2026-11-10"),
      status: "done",
      rates: [{ effectiveFrom: MONTH, ratePaise: 6000 }],
    });
    const saved = await service.save(ENTRY, entry);
    expect(saved).toMatchObject({
      id: entry.id,
      qty: 1000,
      ratePaise: 6000,
      amountPaise: entry.amountPaise,
      updatedBy: service.member.id,
    });
    const [read] = await service.rows(ENTRY, { filters: [equals("id", entry.id)] });
    expect(read).toEqual(saved);
    expect(await service.exists("entry", "entity_id", entity.id)).toBe(true);
  });

  it("keeps the newer edit when an older one arrives", async () => {
    const entry = dayEntry({ entity, date: d("2026-11-10"), status: "done", rates: [] });
    const anHourAgo = createDataService({
      client,
      member: service.member,
      now: () => new Date(Date.now() - 3_600_000),
      isOnline: () => true,
    });
    expect(await anHourAgo.save(ENTRY, { ...entry, note: "stale" })).toBeNull();
    const [read] = await service.rows(ENTRY, { filters: [equals("id", entry.id)] });
    expect(read?.note).toBeNull();
  });

  it("hides a soft-deleted entry from reads", async () => {
    const entry = dayEntry({ entity, date: d("2026-11-10"), status: "done", rates: [] });
    const [current] = await service.rows(ENTRY, { filters: [equals("id", entry.id)] });
    expect(await service.softDelete(ENTRY, current!)).not.toBeNull();
    expect(await service.rows(ENTRY, { filters: [equals("id", entry.id)] })).toEqual([]);
    const withDeleted = await service.rows(ENTRY, {
      filters: [equals("id", entry.id)],
      withDeleted: true,
    });
    expect(withDeleted[0]?.deletedAt).not.toBeNull();
  });

  it("refuses an entry in a settled month with the server's message", async () => {
    settlement = await service.save(
      SETTLEMENT,
      newSettlement({
        entityId: entity.id,
        householdId: entity.householdId,
        month: MONTH,
        status: "settled",
      }),
    );
    expect(settlement).toMatchObject({ status: "settled", settledBy: service.member.id });
    expect(settlement?.amountDuePaise).not.toBeNull();

    const late = dayEntry({ entity, date: d("2026-11-11"), status: "done", rates: [] });
    expect(await failure(service.save(ENTRY, late))).toEqual({
      kind: "refused",
      message: "This month is settled. Unlock it to change its entries.",
    });
  });

  it("unlocks the month through the month writes, clearing the frozen bill", async () => {
    const writes = monthWrites(service, new QueryClient());
    const [locked] = await service.rows(SETTLEMENT, {
      filters: [equals("entity_id", entity.id), equals("month", MONTH.toString())],
    });
    expect(locked?.status).toBe("settled");

    settlement = await writes.setSettlementStatus("open", locked!);
    expect(settlement).toMatchObject({
      status: "open",
      amountDuePaise: null,
      settledAt: null,
      settledBy: null,
    });

    // The month takes entries again.
    const late = dayEntry({ entity, date: d("2026-11-11"), status: "done", rates: [] });
    await writes.saveEntry(late);
    await writes.removeEntry(late);
  });
});

// Reads and writes through PostgREST for the signed-in member's household. Port of
// `DataService` in ios/HomeOS/Data/DataService.swift.
//
// - Reads always filter on the household and skip soft-deleted rows.
// - Writes upsert on `id`, so a retried write lands on the same row, and every write is
//   stamped with the household, the member and the time (CLAUDE.md, "Writes path").
// - Deletes are soft: `deleted_at` is set and the row is saved. No DELETE is ever sent.
// - Every failure is thrown as a `DataFailure` carrying a `DataError`.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { LocalDate } from "../core/localDate";
import { DataFailure, toDataError, type DataError } from "./dataError";
import type { Audited } from "./models";
import type { Table, WritableTable } from "./tables";

/** Who is writing: the signed-in member (from web-auth's session store). */
export interface WritingMember {
  readonly id: string;
  readonly householdId: string;
}

/** A narrowing condition on a read, on top of the household and not-deleted filters. */
export type Filter =
  | { readonly op: "eq"; readonly column: string; readonly value: string }
  | { readonly op: "gte" | "lte"; readonly column: string; readonly value: string }
  | { readonly op: "in"; readonly column: string; readonly values: readonly string[] };

export const equals = (column: string, value: string): Filter => ({ op: "eq", column, value });
export const onOrAfter = (column: string, date: LocalDate): Filter => ({
  op: "gte",
  column,
  value: date.toString(),
});
export const onOrBefore = (column: string, date: LocalDate): Filter => ({
  op: "lte",
  column,
  value: date.toString(),
});
export const oneOf = (column: string, values: readonly string[]): Filter => ({
  op: "in",
  column,
  values,
});

export interface ReadOptions {
  readonly filters?: readonly Filter[];
  /** Ascending. Defaults to `created_at`, as iOS. */
  readonly orderBy?: string;
  /** Include soft-deleted rows. */
  readonly withDeleted?: boolean;
}

export interface DataService {
  readonly member: WritingMember;
  /** The row with this member, this household and the current time on it. */
  stamp<Row extends Audited>(row: Row): Row;
  rows<Row>(table: Table<Row>, options?: ReadOptions): Promise<Row[]>;
  /** Upserts `row` on `id`, stamped. The stored row, or null when the server kept a newer
   *  edit (`skip_stale_update` skipped this one). */
  save<Row extends Audited>(table: WritableTable<Row>, row: Row): Promise<Row | null>;
  /** Sets `deleted_at` and saves. */
  softDelete<Row extends Audited>(table: WritableTable<Row>, row: Row): Promise<Row | null>;
  /** Inserts `row` unless one with its id exists, which is then left exactly as it is. */
  insertIfMissing<Row extends Audited>(table: WritableTable<Row>, row: Row): Promise<void>;
  /** Inserts several rows in one request, so they are stored together or not at all. */
  insert<Row extends { readonly householdId: string }>(
    table: WritableTable<Row>,
    rows: readonly Row[],
  ): Promise<Row[]>;
  /** Calls a Postgres function (`/rpc/<name>`) and ignores its result. */
  call(fn: string, params: Record<string, unknown>): Promise<void>;
  /** Whether any of the household's rows in `table` has `column = value`. */
  exists(table: string, column: string, value: string): Promise<boolean>;
}

interface Options {
  readonly client: SupabaseClient;
  readonly member: WritingMember;
  /** The time writes are stamped with. Tests pass a fixed clock. */
  readonly now?: () => Date;
  readonly isOnline?: () => boolean;
  /** Told of every request the server or the network failed, before it is thrown (the
   *  data provider logs out on `sessionExpired`). */
  readonly onError?: (error: DataError) => void;
}

/** A PostgREST response, as postgrest-js resolves it (it reports failures, never throws). */
interface Response<T> {
  readonly data: T | null;
  readonly error: unknown;
  readonly status: number;
  readonly count?: number | null;
}

async function execute<T>(request: PromiseLike<Response<T>>): Promise<Response<T>> {
  let response: Response<T>;
  try {
    response = await request;
  } catch (error) {
    throw new DataFailure(toDataError(error));
  }
  if (response.error) throw new DataFailure(toDataError(response.error, response.status));
  return response;
}

function decodeAll<Row>(table: Table<Row>, data: unknown): Row[] {
  if (!Array.isArray(data)) {
    throw new DataFailure({ kind: "server", detail: `${table.name}: expected a list` });
  }
  try {
    return data.map(table.decode);
  } catch (error) {
    throw new DataFailure(toDataError(error));
  }
}

const browserOnline = () => typeof navigator === "undefined" || navigator.onLine !== false;

export function createDataService(options: Options): DataService {
  const { client, member } = options;
  const now = options.now ?? (() => new Date());
  const isOnline = options.isOnline ?? browserOnline;

  const run = async <T>(request: PromiseLike<Response<T>>) => {
    try {
      return await execute(request);
    } catch (error) {
      if (error instanceof DataFailure) options.onError?.(error.error);
      throw error;
    }
  };

  /** Writes are refused before sending when offline, as iOS disables the controls. */
  const requireConnection = () => {
    if (!isOnline()) throw new DataFailure({ kind: "offline" });
  };

  const stamp = <Row extends Audited>(row: Row): Row => ({
    ...row,
    householdId: member.householdId,
    updatedBy: member.id,
    clientUpdatedAt: now(),
  });

  const save = async <Row extends Audited>(table: WritableTable<Row>, row: Row) => {
    requireConnection();
    const { data } = await run(
      client
        .from(table.name)
        .upsert(table.encode(stamp(row)), { onConflict: "id" })
        .select(table.columns),
    );
    return decodeAll(table, data)[0] ?? null;
  };

  return {
    member,
    stamp,
    save,

    async rows(table, readOptions = {}) {
      let query = client
        .from(table.name)
        .select(table.columns)
        .eq(table.householdColumn, member.householdId);
      if (table.softDeletes && !readOptions.withDeleted) query = query.is("deleted_at", null);
      for (const filter of readOptions.filters ?? []) {
        if (filter.op === "in") query = query.in(filter.column, [...filter.values]);
        else if (filter.op === "gte") query = query.gte(filter.column, filter.value);
        else if (filter.op === "lte") query = query.lte(filter.column, filter.value);
        else query = query.eq(filter.column, filter.value);
      }
      const { data } = await run(query.order(readOptions.orderBy ?? "created_at"));
      return decodeAll(table, data);
    },

    softDelete(table, row) {
      return save(table, { ...row, deletedAt: now() });
    },

    async insertIfMissing(table, row) {
      requireConnection();
      await run(
        client
          .from(table.name)
          .upsert(table.encode(stamp(row)), { onConflict: "id", ignoreDuplicates: true }),
      );
    },

    async insert<Row extends { readonly householdId: string }>(
      table: WritableTable<Row>,
      rows: readonly Row[],
    ) {
      requireConnection();
      // Only the household for rows without audit columns (`ledger`); the full stamp
      // otherwise.
      const stamped = rows.map((row) =>
        "clientUpdatedAt" in row
          ? stamp(row as Row & Audited)
          : { ...row, householdId: member.householdId },
      );
      const { data } = await run(
        client.from(table.name).insert(stamped.map(table.encode)).select(table.columns),
      );
      return decodeAll(table, data);
    },

    async call(fn, params) {
      requireConnection();
      await run(client.rpc(fn, params));
    },

    async exists(table, column, value) {
      const { count } = await run(
        client
          .from(table)
          .select("id", { head: true, count: "exact" })
          .eq("household_id", member.householdId)
          .eq(column, value),
      );
      return (count ?? 0) > 0;
    },
  };
}

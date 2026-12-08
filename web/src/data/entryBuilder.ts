// The entry and ledger rows the app writes, with the ids and amounts the server expects.
// Port of ios/HomeOS/Data/EntryBuilder.swift.
import { price } from "../core/billCalculator";
import { entryDayId } from "../core/fixedId";
import type { LocalDate } from "../core/localDate";
import type { EntryStatus, RateVersion } from "../core/models";
import type { EntityRecord } from "./models";
import { entryCore, type EntryRecord, type LedgerRecord } from "./records";

/** Null for an empty or all-space string, else the trimmed text. */
export function nilIfBlank(text: string | null | undefined): string | null {
  const trimmed = text?.trim() ?? "";
  return trimmed === "" ? null : trimmed;
}

/** The once-a-day entry for `entity` on `date`, on its fixed id so two phones logging the
 *  same day land on one row. Per-unit `done` entries carry the quantity and the amount at
 *  the day's rate, so the screen shows it at once (the server's `price_entry` works it out
 *  again). Other statuses carry no quantity or amount: their bills come from the schedule. */
export function dayEntry(fields: {
  entity: EntityRecord;
  date: LocalDate;
  status: EntryStatus;
  qty?: number | null;
  note?: string | null;
  rates: readonly RateVersion[];
}): EntryRecord {
  const { entity, date, status, rates } = fields;
  const entry: EntryRecord = {
    id: entryDayId(entity.id, date),
    householdId: entity.householdId,
    entityId: entity.id,
    date,
    slot: "day",
    status,
    qty: null,
    ratePaise: null,
    rateOverridden: false,
    amountPaise: 0,
    note: nilIfBlank(fields.note),
    updatedBy: null,
    clientUpdatedAt: null,
    deletedAt: null,
  };
  const scale = entity.unitScale;
  if (entity.billing !== "per_unit" || status !== "done" || scale === null) return entry;
  const qty = fields.qty ?? entity.defaultQty ?? scale;
  const priced = price(entryCore({ ...entry, qty }), scale, rates);
  return { ...entry, qty, ratePaise: priced.ratePaise, amountPaise: priced.amountPaise };
}

/** A one-off job on a random id (several can share a day). */
export function jobEntry(fields: {
  entity: EntityRecord;
  date: LocalDate;
  amountPaise: number;
  note?: string | null;
}): EntryRecord {
  return {
    id: crypto.randomUUID(),
    householdId: fields.entity.householdId,
    entityId: fields.entity.id,
    date: fields.date,
    slot: null,
    status: "job",
    qty: null,
    ratePaise: null,
    rateOverridden: false,
    amountPaise: fields.amountPaise,
    note: nilIfBlank(fields.note),
    updatedBy: null,
    clientUpdatedAt: null,
    deletedAt: null,
  };
}

/** The payment for a job: money out of `accountId`, made by `memberId`. */
export function jobPayment(job: EntryRecord, accountId: string, memberId: string): LedgerRecord {
  return {
    id: crypto.randomUUID(),
    householdId: job.householdId,
    date: job.date,
    kind: "job_payment",
    amountPaise: -job.amountPaise,
    accountId,
    memberId,
    categoryId: null,
    entityId: job.entityId,
    settlementId: null,
    entryId: job.id,
    note: job.note,
    reversesId: null,
    transferGroupId: null,
    createdAt: null,
    createdBy: null,
  };
}

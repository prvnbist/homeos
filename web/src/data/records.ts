// The rows the delivery, help, subscription, settle and ledger screens read and write.
// Port of ios/HomeOS/Data/Records.swift. Each record writes every column it owns, nulls
// included, so an upsert can clear a field or bring back a soft-deleted row; the
// exceptions (settlement's frozen fields, the insert-only ledger) are noted on them.
import { rateId, scheduleId, settlementId } from "../core/fixedId";
import type { LocalDate } from "../core/localDate";
import {
  ENTRY_SLOTS,
  ENTRY_STATUSES,
  type Entry,
  type EntrySlot,
  type EntryStatus,
  type RateVersion,
  type ScheduleVersion,
} from "../core/models";
import { RRule } from "../core/rrule";
import { rowReader } from "./decode";
import { decodeAudit, encodeAudit, type Audited } from "./models";
import { formatTimestamp } from "./timestamp";

/** Fields a new row starts with before the write helper stamps it. */
const UNSTAMPED = { updatedBy: null, clientUpdatedAt: null, deletedAt: null } as const;

// MARK: entity_schedule

export const SCHEDULE_TABLE = "entity_schedule";
export const SCHEDULE_COLUMNS =
  "id, household_id, entity_id, rrule, effective_from, updated_by, client_updated_at, deleted_at";

/** `entity_schedule`: a recurrence from a start date. Fixed id: entity + effective_from. */
export interface ScheduleRecord extends Audited {
  readonly entityId: string;
  readonly rrule: string;
  readonly effectiveFrom: LocalDate;
}

export function newSchedule(fields: {
  entityId: string;
  householdId: string;
  rrule: string;
  effectiveFrom: LocalDate;
}): ScheduleRecord {
  return { id: scheduleId(fields.entityId, fields.effectiveFrom), ...fields, ...UNSTAMPED };
}

export function decodeSchedule(row: unknown): ScheduleRecord {
  const read = rowReader(SCHEDULE_TABLE, row);
  return {
    id: read.uuid("id"),
    entityId: read.uuid("entity_id"),
    rrule: read.text("rrule"),
    effectiveFrom: read.date("effective_from"),
    ...decodeAudit(read),
  };
}

export function encodeSchedule(schedule: ScheduleRecord) {
  return {
    id: schedule.id,
    entity_id: schedule.entityId,
    rrule: schedule.rrule,
    effective_from: schedule.effectiveFrom.toString(),
    ...encodeAudit(schedule),
  };
}

/** The version for bill maths; null if the stored rule can't be read. */
export function scheduleVersion(schedule: ScheduleRecord): ScheduleVersion | null {
  try {
    return {
      effectiveFrom: schedule.effectiveFrom,
      rrule: RRule.parse(schedule.rrule),
      isDeleted: schedule.deletedAt !== null,
    };
  } catch {
    return null;
  }
}

// MARK: entity_rate

export const RATE_TABLE = "entity_rate";
export const RATE_COLUMNS =
  "id, household_id, entity_id, rate_paise, effective_from, updated_by, client_updated_at, deleted_at";

/** `entity_rate`: a price from a start date. Fixed id: entity + effective_from. */
export interface RateRecord extends Audited {
  readonly entityId: string;
  readonly ratePaise: number;
  readonly effectiveFrom: LocalDate;
}

export function newRate(fields: {
  entityId: string;
  householdId: string;
  ratePaise: number;
  effectiveFrom: LocalDate;
}): RateRecord {
  return { id: rateId(fields.entityId, fields.effectiveFrom), ...fields, ...UNSTAMPED };
}

export function decodeRate(row: unknown): RateRecord {
  const read = rowReader(RATE_TABLE, row);
  return {
    id: read.uuid("id"),
    entityId: read.uuid("entity_id"),
    ratePaise: read.int("rate_paise"),
    effectiveFrom: read.date("effective_from"),
    ...decodeAudit(read),
  };
}

export function encodeRate(rate: RateRecord) {
  return {
    id: rate.id,
    entity_id: rate.entityId,
    rate_paise: rate.ratePaise,
    effective_from: rate.effectiveFrom.toString(),
    ...encodeAudit(rate),
  };
}

export function rateVersion(rate: RateRecord): RateVersion {
  return {
    id: rate.id,
    effectiveFrom: rate.effectiveFrom,
    ratePaise: rate.ratePaise,
    isDeleted: rate.deletedAt !== null,
  };
}

// MARK: entry

export const ENTRY_TABLE = "entry";
export const ENTRY_COLUMNS =
  "id, household_id, entity_id, date, slot, status, qty, rate_paise, rate_overridden, amount_paise, note, updated_by, client_updated_at, deleted_at";

/** `entry`: something that happened on a date. Daily entries use the fixed id
 *  `entry|<entity>|<date>|day`; jobs use random ids. An entry's date never changes. */
export interface EntryRecord extends Audited {
  readonly entityId: string;
  readonly date: LocalDate;
  readonly slot: EntrySlot | null;
  readonly status: EntryStatus;
  readonly qty: number | null;
  readonly ratePaise: number | null;
  readonly rateOverridden: boolean;
  readonly amountPaise: number;
  readonly note: string | null;
}

export function decodeEntry(row: unknown): EntryRecord {
  const read = rowReader(ENTRY_TABLE, row);
  return {
    id: read.uuid("id"),
    entityId: read.uuid("entity_id"),
    date: read.date("date"),
    slot: read.oneOfOrNull("slot", ENTRY_SLOTS),
    status: read.oneOf("status", ENTRY_STATUSES),
    qty: read.intOrNull("qty"),
    ratePaise: read.intOrNull("rate_paise"),
    rateOverridden: read.bool("rate_overridden"),
    amountPaise: read.int("amount_paise"),
    note: read.textOrNull("note"),
    ...decodeAudit(read),
  };
}

export function encodeEntry(entry: EntryRecord) {
  return {
    id: entry.id,
    entity_id: entry.entityId,
    date: entry.date.toString(),
    slot: entry.slot,
    status: entry.status,
    qty: entry.qty,
    rate_paise: entry.ratePaise,
    rate_overridden: entry.rateOverridden,
    amount_paise: entry.amountPaise,
    note: entry.note,
    ...encodeAudit(entry),
  };
}

/** The money fields, for the bill calculator. */
export function entryCore(entry: EntryRecord): Entry {
  return {
    date: entry.date,
    slot: entry.slot,
    status: entry.status,
    qty: entry.qty,
    ratePaise: entry.ratePaise,
    rateOverridden: entry.rateOverridden,
    amountPaise: entry.amountPaise,
    isDeleted: entry.deletedAt !== null,
  };
}

// MARK: settlement

export const SETTLEMENT_TABLE = "settlement";
export const SETTLEMENT_COLUMNS =
  "id, household_id, entity_id, month, status, amount_due_paise, settled_at, settled_by, updated_by, client_updated_at, deleted_at";

export const SETTLEMENT_STATUSES = ["open", "settled"] as const;
export type SettlementStatus = (typeof SETTLEMENT_STATUSES)[number];

/** `settlement`: one entity's bill for one month, open or settled (locked). Fixed id:
 *  entity + month. The server owns `amount_due_paise`, `settled_at` and `settled_by`: it
 *  freezes them when the row becomes settled and clears them on unlock, so the app reads
 *  them but never sends them. */
export interface SettlementRecord extends Audited {
  readonly entityId: string;
  /** The 1st of the month. */
  readonly month: LocalDate;
  readonly status: SettlementStatus;
  readonly amountDuePaise: number | null;
  readonly settledAt: Date | null;
  readonly settledBy: string | null;
}

/** A new settlement on its fixed id. */
export function newSettlement(fields: {
  entityId: string;
  householdId: string;
  month: LocalDate;
  status: SettlementStatus;
}): SettlementRecord {
  const month = fields.month.firstOfMonth;
  return {
    id: settlementId(fields.entityId, month),
    ...fields,
    month,
    amountDuePaise: null,
    settledAt: null,
    settledBy: null,
    ...UNSTAMPED,
  };
}

export function decodeSettlement(row: unknown): SettlementRecord {
  const read = rowReader(SETTLEMENT_TABLE, row);
  return {
    id: read.uuid("id"),
    entityId: read.uuid("entity_id"),
    month: read.date("month"),
    status: read.oneOf("status", SETTLEMENT_STATUSES),
    amountDuePaise: read.intOrNull("amount_due_paise"),
    settledAt: read.timestampOrNull("settled_at"),
    settledBy: read.uuidOrNull("settled_by"),
    ...decodeAudit(read),
  };
}

/** The columns the app owns, nulls included; the frozen fields are left to the server. */
export function encodeSettlement(settlement: SettlementRecord) {
  return {
    id: settlement.id,
    entity_id: settlement.entityId,
    month: settlement.month.toString(),
    status: settlement.status,
    ...encodeAudit(settlement),
  };
}

export function isSettled(settlement: SettlementRecord): boolean {
  return settlement.status === "settled" && settlement.deletedAt === null;
}

// MARK: account

export const ACCOUNT_TABLE = "account";
export const ACCOUNT_COLUMNS =
  "id, household_id, name, kind, owner_member_id, last4, archived_at, updated_by, client_updated_at, deleted_at";

export const ACCOUNT_KINDS = ["bank", "card", "upi", "cash", "wallet"] as const;
export type AccountKind = (typeof ACCOUNT_KINDS)[number];

/** `account`: where money comes from. A null owner means joint. */
export interface AccountRecord extends Audited {
  readonly name: string;
  readonly kind: AccountKind;
  readonly ownerMemberId: string | null;
  readonly last4: string | null;
  readonly archivedAt: Date | null;
}

export function decodeAccount(row: unknown): AccountRecord {
  const read = rowReader(ACCOUNT_TABLE, row);
  return {
    id: read.uuid("id"),
    name: read.text("name"),
    kind: read.oneOf("kind", ACCOUNT_KINDS),
    ownerMemberId: read.uuidOrNull("owner_member_id"),
    last4: read.textOrNull("last4"),
    archivedAt: read.timestampOrNull("archived_at"),
    ...decodeAudit(read),
  };
}

/** Every column, nulls included, so un-archiving or clearing last4 reaches the server. */
export function encodeAccount(account: AccountRecord) {
  return {
    id: account.id,
    name: account.name,
    kind: account.kind,
    owner_member_id: account.ownerMemberId,
    last4: account.last4,
    archived_at: account.archivedAt && formatTimestamp(account.archivedAt),
    ...encodeAudit(account),
  };
}

// MARK: category

export const CATEGORY_TABLE = "category";
export const CATEGORY_COLUMNS = "id, name";

/** `category`, for the setup form's picker. Read-only. */
export interface CategoryRecord {
  readonly id: string;
  readonly name: string;
}

export function decodeCategory(row: unknown): CategoryRecord {
  const read = rowReader(CATEGORY_TABLE, row);
  return { id: read.uuid("id"), name: read.text("name") };
}

// MARK: ledger

export const LEDGER_TABLE = "ledger";
export const LEDGER_COLUMNS =
  "id, household_id, date, kind, amount_paise, account_id, member_id, category_id, entity_id, settlement_id, entry_id, note, reverses_id, transfer_group_id, created_at, created_by";

export const LEDGER_KINDS = [
  "bill_payment",
  "job_payment",
  "renewal",
  "expense",
  "refund",
  "transfer",
  "adjustment",
] as const;
export type LedgerKind = (typeof LEDGER_KINDS)[number];

/** `ledger`: append-only. It has no update or soft-delete columns; a mistake is undone with
 *  a reversing row. `created_at` and `created_by` are read, never sent (the server stamps
 *  them). */
export interface LedgerRecord {
  readonly id: string;
  readonly householdId: string;
  readonly date: LocalDate;
  readonly kind: LedgerKind;
  /** Signed: money out is negative. */
  readonly amountPaise: number;
  readonly accountId: string;
  readonly memberId: string;
  readonly categoryId: string | null;
  readonly entityId: string | null;
  /** The bill a `bill_payment` pays. */
  readonly settlementId: string | null;
  readonly entryId: string | null;
  readonly note: string | null;
  /** The row this one undoes. */
  readonly reversesId: string | null;
  /** Shared by a transfer's two rows. */
  readonly transferGroupId: string | null;
  readonly createdAt: Date | null;
  readonly createdBy: string | null;
}

export function decodeLedger(row: unknown): LedgerRecord {
  const read = rowReader(LEDGER_TABLE, row);
  return {
    id: read.uuid("id"),
    householdId: read.uuid("household_id"),
    date: read.date("date"),
    kind: read.oneOf("kind", LEDGER_KINDS),
    amountPaise: read.int("amount_paise"),
    accountId: read.uuid("account_id"),
    memberId: read.uuid("member_id"),
    categoryId: read.uuidOrNull("category_id"),
    entityId: read.uuidOrNull("entity_id"),
    settlementId: read.uuidOrNull("settlement_id"),
    entryId: read.uuidOrNull("entry_id"),
    note: read.textOrNull("note"),
    reversesId: read.uuidOrNull("reverses_id"),
    transferGroupId: read.uuidOrNull("transfer_group_id"),
    createdAt: read.timestampOrNull("created_at"),
    createdBy: read.uuidOrNull("created_by"),
  };
}

/** The row that undoes `row`: same kind, account, links and transfer group, opposite
 *  amount, on a new random id. The server allows one per row (`guard_ledger_reversal`). */
export function reversal(row: LedgerRecord, note: string | null = row.note): LedgerRecord {
  return {
    ...row,
    id: crypto.randomUUID(),
    amountPaise: -row.amountPaise,
    note,
    reversesId: row.id,
    createdAt: null,
    createdBy: null,
  };
}

/** The columns a new row sets; nulls are left out (an insert, never an upsert), and no
 *  audit column is ever sent. */
export function encodeLedger(row: LedgerRecord) {
  const optional = {
    category_id: row.categoryId,
    entity_id: row.entityId,
    entry_id: row.entryId,
    settlement_id: row.settlementId,
    note: row.note,
    reverses_id: row.reversesId,
    transfer_group_id: row.transferGroupId,
  };
  return {
    id: row.id,
    household_id: row.householdId,
    date: row.date.toString(),
    kind: row.kind,
    amount_paise: row.amountPaise,
    account_id: row.accountId,
    member_id: row.memberId,
    ...Object.fromEntries(Object.entries(optional).filter(([, value]) => value !== null)),
  };
}

// Each table the data service reads or writes: its name, select list and record codecs.
// The service takes these instead of a table name, so a read always decodes with the
// record's own decoder and a write always encodes with its own encoder.
import {
  decodeEntity,
  decodeHousehold,
  decodeMember,
  encodeEntity,
  ENTITY_COLUMNS,
  ENTITY_TABLE,
  HOUSEHOLD_COLUMNS,
  MEMBER_COLUMNS,
  type EntityRecord,
  type HouseholdRecord,
  type MemberRecord,
} from "./models";
import {
  ACCOUNT_COLUMNS,
  ACCOUNT_TABLE,
  CATEGORY_COLUMNS,
  CATEGORY_TABLE,
  decodeAccount,
  decodeCategory,
  decodeEntry,
  decodeLedger,
  decodeRate,
  decodeSchedule,
  decodeSettlement,
  encodeAccount,
  encodeEntry,
  encodeLedger,
  encodeRate,
  encodeSchedule,
  encodeSettlement,
  ENTRY_COLUMNS,
  ENTRY_TABLE,
  LEDGER_COLUMNS,
  LEDGER_TABLE,
  RATE_COLUMNS,
  RATE_TABLE,
  SCHEDULE_COLUMNS,
  SCHEDULE_TABLE,
  SETTLEMENT_COLUMNS,
  SETTLEMENT_TABLE,
  type AccountRecord,
  type CategoryRecord,
  type EntryRecord,
  type LedgerRecord,
  type RateRecord,
  type ScheduleRecord,
  type SettlementRecord,
} from "./records";

/** A table the app reads. */
export interface Table<Row> {
  readonly name: string;
  readonly columns: string;
  readonly decode: (row: unknown) => Row;
  /** False for a table with no `deleted_at` (`household`, and the append-only `ledger`). */
  readonly softDeletes: boolean;
  /** The column that holds the household: `household_id`, or `id` on `household` itself. */
  readonly householdColumn: "household_id" | "id";
}

/** A table the app also writes. */
export interface WritableTable<Row> extends Table<Row> {
  readonly encode: (row: Row) => Record<string, unknown>;
}

export const HOUSEHOLD: Table<HouseholdRecord> = {
  name: "household",
  columns: HOUSEHOLD_COLUMNS,
  decode: decodeHousehold,
  softDeletes: false,
  householdColumn: "id",
};

export const MEMBER: Table<MemberRecord> = {
  name: "member",
  columns: MEMBER_COLUMNS,
  decode: decodeMember,
  softDeletes: true,
  householdColumn: "household_id",
};

export const ENTITY: WritableTable<EntityRecord> = {
  name: ENTITY_TABLE,
  columns: ENTITY_COLUMNS,
  decode: decodeEntity,
  encode: encodeEntity,
  softDeletes: true,
  householdColumn: "household_id",
};

export const SCHEDULE: WritableTable<ScheduleRecord> = {
  name: SCHEDULE_TABLE,
  columns: SCHEDULE_COLUMNS,
  decode: decodeSchedule,
  encode: encodeSchedule,
  softDeletes: true,
  householdColumn: "household_id",
};

export const RATE: WritableTable<RateRecord> = {
  name: RATE_TABLE,
  columns: RATE_COLUMNS,
  decode: decodeRate,
  encode: encodeRate,
  softDeletes: true,
  householdColumn: "household_id",
};

export const ENTRY: WritableTable<EntryRecord> = {
  name: ENTRY_TABLE,
  columns: ENTRY_COLUMNS,
  decode: decodeEntry,
  encode: encodeEntry,
  softDeletes: true,
  householdColumn: "household_id",
};

export const SETTLEMENT: WritableTable<SettlementRecord> = {
  name: SETTLEMENT_TABLE,
  columns: SETTLEMENT_COLUMNS,
  decode: decodeSettlement,
  encode: encodeSettlement,
  softDeletes: true,
  householdColumn: "household_id",
};

export const ACCOUNT: WritableTable<AccountRecord> = {
  name: ACCOUNT_TABLE,
  columns: ACCOUNT_COLUMNS,
  decode: decodeAccount,
  encode: encodeAccount,
  softDeletes: true,
  householdColumn: "household_id",
};

export const CATEGORY: Table<CategoryRecord> = {
  name: CATEGORY_TABLE,
  columns: CATEGORY_COLUMNS,
  decode: decodeCategory,
  softDeletes: true,
  householdColumn: "household_id",
};

export const LEDGER: WritableTable<LedgerRecord> = {
  name: LEDGER_TABLE,
  columns: LEDGER_COLUMNS,
  decode: decodeLedger,
  encode: encodeLedger,
  softDeletes: false,
  householdColumn: "household_id",
};

// `household`, `member` and `entity`, and the units entities are counted in. Port of
// ios/HomeOS/Data/Models.swift. Records keep the app's camelCase names; `decode…` reads the
// snake_case row PostgREST returns and `encode…` writes it back with every column the
// record owns, nulls included (CLAUDE.md, "Writes path").
import { format as formatDecimal } from "../core/decimalInput";
import type { LocalDate } from "../core/localDate";
import { BILLINGS, type Billing } from "../core/models";
import { rowReader, type RowReader } from "./decode";
import { formatTimestamp } from "./timestamp";

/** The audit columns every household row the app writes carries. */
export interface Audited {
  readonly id: string;
  readonly householdId: string;
  readonly updatedBy: string | null;
  readonly clientUpdatedAt: Date | null;
  readonly deletedAt: Date | null;
}

/** The audit columns as they go on the wire. */
export function encodeAudit(row: Audited) {
  return {
    household_id: row.householdId,
    updated_by: row.updatedBy,
    client_updated_at: row.clientUpdatedAt && formatTimestamp(row.clientUpdatedAt),
    deleted_at: row.deletedAt && formatTimestamp(row.deletedAt),
  };
}

export function decodeAudit(read: RowReader) {
  return {
    householdId: read.uuid("household_id"),
    updatedBy: read.uuidOrNull("updated_by"),
    clientUpdatedAt: read.timestampOrNull("client_updated_at"),
    deletedAt: read.timestampOrNull("deleted_at"),
  };
}

// MARK: household, member

/** `household`: read-only for the app apart from its name. */
export interface HouseholdRecord {
  readonly id: string;
  readonly name: string;
}

export const HOUSEHOLD_COLUMNS = "id, name";

export function decodeHousehold(row: unknown): HouseholdRecord {
  const read = rowReader("household", row);
  return { id: read.uuid("id"), name: read.text("name") };
}

/** `member`, limited to the columns the app may select. `code_hash`, `failed_attempts` and
 *  `locked_until` are never granted, so they are never requested. */
export interface MemberRecord {
  readonly id: string;
  readonly householdId: string;
  readonly username: string;
  readonly displayName: string;
}

export const MEMBER_COLUMNS = "id, household_id, username, display_name";

export function decodeMember(row: unknown): MemberRecord {
  const read = rowReader("member", row);
  return {
    id: read.uuid("id"),
    householdId: read.uuid("household_id"),
    username: read.text("username"),
    displayName: read.text("display_name"),
  };
}

// MARK: entity

export const ENTITY_TABLE = "entity";

export const ENTITY_COLUMNS =
  "id, household_id, name, type, billing, category_id, unit, unit_scale, default_qty, prorate, status, ends_on, default_account_id, meta, updated_by, client_updated_at, deleted_at";

export const ENTITY_KINDS = ["delivery", "help", "subscription"] as const;
export type EntityKind = (typeof ENTITY_KINDS)[number];

export const ENTITY_STATUSES = ["active", "paused", "cancelled"] as const;
export type EntityStatus = (typeof ENTITY_STATUSES)[number];

/** Display-only details (`entity.meta`). Nothing here drives money. */
export interface EntityMeta {
  readonly phone?: string | null;
  /** What a person does ("Plumber", "Fixes taps"). */
  readonly role?: string | null;
}

/** `entity`: a delivery, a help or a subscription. */
export interface EntityRecord extends Audited {
  readonly name: string;
  readonly type: EntityKind;
  readonly billing: Billing;
  readonly categoryId: string | null;
  readonly unit: string | null;
  readonly unitScale: number | null;
  readonly defaultQty: number | null;
  readonly prorate: boolean;
  readonly status: EntityStatus;
  readonly endsOn: LocalDate | null;
  readonly defaultAccountId: string | null;
  readonly meta: EntityMeta;
}

function decodeMeta(value: Readonly<Record<string, unknown>>): EntityMeta {
  // Like Swift's `Meta`: only the known keys, each a string or absent.
  const text = (key: string) => (typeof value[key] === "string" ? value[key] : null);
  const meta: { phone?: string; role?: string } = {};
  const phone = text("phone");
  const role = text("role");
  if (phone !== null) meta.phone = phone;
  if (role !== null) meta.role = role;
  return meta;
}

/** As Swift encodes `Meta`: keys with a value only. */
function encodeMeta(meta: EntityMeta) {
  const out: { phone?: string; role?: string } = {};
  if (meta.phone != null) out.phone = meta.phone;
  if (meta.role != null) out.role = meta.role;
  return out;
}

export function decodeEntity(row: unknown): EntityRecord {
  const read = rowReader(ENTITY_TABLE, row);
  return {
    id: read.uuid("id"),
    name: read.text("name"),
    type: read.oneOf("type", ENTITY_KINDS),
    billing: read.oneOf("billing", BILLINGS),
    categoryId: read.uuidOrNull("category_id"),
    unit: read.textOrNull("unit"),
    unitScale: read.intOrNull("unit_scale"),
    defaultQty: read.intOrNull("default_qty"),
    prorate: read.bool("prorate"),
    status: read.oneOf("status", ENTITY_STATUSES),
    endsOn: read.dateOrNull("ends_on"),
    defaultAccountId: read.uuidOrNull("default_account_id"),
    meta: decodeMeta(read.object("meta")),
    ...decodeAudit(read),
  };
}

/** Every column, nulls included, so clearing a field (resuming a paused entity clears
 *  `ends_on`) reaches the server instead of being left out of the upsert. */
export function encodeEntity(entity: EntityRecord) {
  return {
    id: entity.id,
    name: entity.name,
    type: entity.type,
    billing: entity.billing,
    category_id: entity.categoryId,
    unit: entity.unit,
    unit_scale: entity.unitScale,
    default_qty: entity.defaultQty,
    prorate: entity.prorate,
    status: entity.status,
    ends_on: entity.endsOn?.toString() ?? null,
    default_account_id: entity.defaultAccountId,
    meta: encodeMeta(entity.meta),
    ...encodeAudit(entity),
  };
}

/** Whether the entity applies on `date`: not deleted, and active or not yet past its last
 *  day. */
export function entityApplies(entity: EntityRecord, date: LocalDate): boolean {
  if (entity.deletedAt !== null) return false;
  if (entity.endsOn !== null) return !entity.endsOn.isBefore(date);
  return entity.status === "active";
}

/** The unit this entity is counted in, for per-unit billing. */
export function entityCountUnit(entity: EntityRecord): CountUnit | null {
  return (COUNT_UNITS as readonly string[]).includes(entity.unit ?? "")
    ? (entity.unit as CountUnit)
    : null;
}

// MARK: count units

/** `entity.unit`, with the scale quantities are stored at. */
export const COUNT_UNITS = ["litre", "kg", "piece", "packet", "can", "cloth"] as const;
export type CountUnit = (typeof COUNT_UNITS)[number];

/** Smallest units per unit: litres as ml, kg as g, the rest as a count. */
export function countUnitScale(unit: CountUnit): number {
  return unit === "litre" || unit === "kg" ? 1000 : 1;
}

/** The name in the picker. */
export function countUnitTitle(unit: CountUnit): string {
  const titles: Record<CountUnit, string> = {
    litre: "Litres",
    kg: "Kilograms",
    piece: "Pieces",
    packet: "Packets",
    can: "Cans",
    cloth: "Clothes",
  };
  return titles[unit];
}

/** The unit after a quantity: "2 L", "1 packet", "12 clothes". */
export function countUnitLabel(unit: CountUnit, qty: number): string {
  const scale = countUnitScale(unit);
  const amount = formatDecimal(qty, scale);
  const one = qty === scale;
  switch (unit) {
    case "litre":
      return `${amount} L`;
    case "kg":
      return `${amount} kg`;
    case "piece":
      return `${amount} ${one ? "piece" : "pieces"}`;
    case "packet":
      return `${amount} ${one ? "packet" : "packets"}`;
    case "can":
      return `${amount} ${one ? "can" : "cans"}`;
    case "cloth":
      return `${amount} ${one ? "cloth" : "clothes"}`;
  }
}

/** The rate's unit: "per L", "per packet". */
export function countUnitPerLabel(unit: CountUnit): string {
  const labels: Record<CountUnit, string> = {
    litre: "per L",
    kg: "per kg",
    piece: "per piece",
    packet: "per packet",
    can: "per can",
    cloth: "per cloth",
  };
  return labels[unit];
}

// Port of HomeOSCore/FixedID.swift. UUID v5 IDs for rows that must exist only once, so
// two devices writing the same thing land on the same row. Must match `fixed_id()` in SQL.
//
// IDs are lower-case strings, as Postgres prints them. Builders are synchronous: the
// `uuid` package hashes in JavaScript (Web Crypto's SHA-1 is async only).
import { v5, validate } from "uuid";
import type { LocalDate } from "./localDate";

/** Shared by the app and the server. Never change it: every fixed ID depends on it. */
export const FIXED_ID_NAMESPACE = "83328a8d-4e27-4715-927e-9ddf48ef1caf";

/** RFC 4122 version 5: SHA-1 of the namespace bytes followed by the UTF-8 name. */
export function makeFixedId(name: string, namespace: string = FIXED_ID_NAMESPACE): string {
  return v5(name, namespace);
}

/** The once-a-day entry: `entry|<entity>|<yyyy-mm-dd>|day`. */
export function entryDayId(entity: string, date: LocalDate): string {
  return makeFixedId(`entry|${key(entity)}|${date.toString()}|day`);
}

/** A renewal charge: `entry|<entity>|<yyyy-mm-dd>|renewal`. */
export function entryRenewalId(entity: string, date: LocalDate): string {
  return makeFixedId(`entry|${key(entity)}|${date.toString()}|renewal`);
}

/** One entity's bill for a month: `settlement|<entity>|<yyyy-mm-01>`. */
export function settlementId(entity: string, month: LocalDate): string {
  return makeFixedId(`settlement|${key(entity)}|${month.firstOfMonth.toString()}`);
}

/** A rate version: `rate|<entity>|<effective_from>`. */
export function rateId(entity: string, effectiveFrom: LocalDate): string {
  return makeFixedId(`rate|${key(entity)}|${effectiveFrom.toString()}`);
}

/** A schedule version: `schedule|<entity>|<effective_from>`. */
export function scheduleId(entity: string, effectiveFrom: LocalDate): string {
  return makeFixedId(`schedule|${key(entity)}|${effectiveFrom.toString()}`);
}

/** The ledger row for a renewal: `ledger|renewal|<entity>|<yyyy-mm-dd>`. */
export function ledgerRenewalId(entity: string, date: LocalDate): string {
  return makeFixedId(`ledger|renewal|${key(entity)}|${date.toString()}`);
}

/**
 * The entity ID as Postgres prints it: lower case. Swift's `UUID` type guarantees a
 * real UUID; here a string is checked instead, so a wrong ID fails loudly.
 */
function key(entity: string): string {
  if (!validate(entity))
    throw new RangeError(`entity must be a UUID, got ${JSON.stringify(entity)}`);
  return entity.toLowerCase();
}

// Checked reads of a PostgREST row. iOS gets this from `Decodable`; here every column a
// record selects is read through one of these, so a row the app can't trust fails as a
// whole instead of becoming a half-filled record. Errors name the table and column, never
// the value, so no household data reaches a log.
import { LocalDate } from "../core/localDate";
import { parseTimestamp } from "./timestamp";

export class DecodeError extends Error {
  readonly table: string;
  readonly column: string;

  constructor(table: string, column: string) {
    super(`${table}.${column} is not readable`);
    this.name = "DecodeError";
    this.table = table;
    this.column = column;
  }
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type JsonObject = Readonly<Record<string, unknown>>;

function isObject(value: unknown): value is JsonObject {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/** Reads the columns of one row of `table`. Every column read must be present in the row;
 *  only the `…OrNull` readers accept `null`. */
export interface RowReader {
  uuid(column: string): string;
  uuidOrNull(column: string): string | null;
  text(column: string): string;
  textOrNull(column: string): string | null;
  date(column: string): LocalDate;
  dateOrNull(column: string): LocalDate | null;
  /** A safe integer: paise, quantities in their smallest unit, counts. */
  int(column: string): number;
  intOrNull(column: string): number | null;
  bool(column: string): boolean;
  oneOf<T extends string>(column: string, values: readonly T[]): T;
  oneOfOrNull<T extends string>(column: string, values: readonly T[]): T | null;
  timestamp(column: string): Date;
  timestampOrNull(column: string): Date | null;
  object(column: string): JsonObject;
}

export function rowReader(table: string, value: unknown): RowReader {
  if (!isObject(value)) throw new DecodeError(table, "*");
  const row = value;

  function present(column: string): unknown {
    if (!(column in row)) throw new DecodeError(table, column);
    return row[column];
  }

  /** Reads a required column with `read`, which returns undefined for a bad value. */
  function required<T>(column: string, read: (raw: unknown) => T | undefined): T {
    const result = read(present(column));
    if (result === undefined) throw new DecodeError(table, column);
    return result;
  }

  function nullable<T>(column: string, read: (raw: unknown) => T | undefined): T | null {
    const raw = present(column);
    if (raw === null) return null;
    const result = read(raw);
    if (result === undefined) throw new DecodeError(table, column);
    return result;
  }

  const readUuid = (raw: unknown) =>
    typeof raw === "string" && UUID.test(raw) ? raw.toLowerCase() : undefined;
  const readText = (raw: unknown) => (typeof raw === "string" ? raw : undefined);
  const readDate = (raw: unknown) =>
    typeof raw === "string" ? (LocalDate.parse(raw) ?? undefined) : undefined;
  const readInt = (raw: unknown) =>
    typeof raw === "number" && Number.isSafeInteger(raw) ? raw : undefined;
  const readBool = (raw: unknown) => (typeof raw === "boolean" ? raw : undefined);
  const readTimestamp = (raw: unknown) =>
    typeof raw === "string" ? (parseTimestamp(raw) ?? undefined) : undefined;
  const readObject = (raw: unknown) => (isObject(raw) ? raw : undefined);
  const readOneOf =
    <T extends string>(values: readonly T[]) =>
    (raw: unknown) =>
      typeof raw === "string" && (values as readonly string[]).includes(raw)
        ? (raw as T)
        : undefined;

  return {
    uuid: (column) => required(column, readUuid),
    uuidOrNull: (column) => nullable(column, readUuid),
    text: (column) => required(column, readText),
    textOrNull: (column) => nullable(column, readText),
    date: (column) => required(column, readDate),
    dateOrNull: (column) => nullable(column, readDate),
    int: (column) => required(column, readInt),
    intOrNull: (column) => nullable(column, readInt),
    bool: (column) => required(column, readBool),
    oneOf: (column, values) => required(column, readOneOf(values)),
    oneOfOrNull: (column, values) => nullable(column, readOneOf(values)),
    timestamp: (column) => required(column, readTimestamp),
    timestampOrNull: (column) => nullable(column, readTimestamp),
    object: (column) => required(column, readObject),
  };
}

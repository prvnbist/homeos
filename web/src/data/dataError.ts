// A failed read or write, worded for the member. Port of `DataError` in
// ios/HomeOS/Data/DataService.swift: same kinds, same messages, same mapping from Postgres
// error codes.
import { isAuthError } from "@supabase/supabase-js";
import { DecodeError } from "./decode";

export type DataError =
  /** The device can't reach the server. */
  | { readonly kind: "offline" }
  /** The session ended; the member has to log in again. */
  | { readonly kind: "sessionExpired" }
  /** The server refused the change and said why, in words meant for people. */
  | { readonly kind: "refused"; readonly message: string }
  /** Row-level security or a missing grant refused it. */
  | { readonly kind: "notAllowed" }
  /** The row would duplicate one that already exists. */
  | { readonly kind: "duplicate" }
  /** Anything else. `detail` is for debugging and is never shown. */
  | { readonly kind: "server"; readonly detail: string };

export function dataErrorMessage(error: DataError): string {
  switch (error.kind) {
    case "offline":
      return "No connection. Changes need the internet.";
    case "sessionExpired":
      return "Your session ended. Log in again.";
    case "refused":
      return error.message;
    case "notAllowed":
      return "You can’t change that.";
    case "duplicate":
      return "That already exists.";
    case "server":
      return "Something went wrong. Pull down to try again.";
  }
}

/** Thrown by the data layer, so callers catch one type and read `.error`. */
export class DataFailure extends Error {
  readonly error: DataError;

  constructor(error: DataError) {
    super(dataErrorMessage(error));
    this.name = "DataFailure";
    this.error = error;
  }
}

/** Postgres error codes whose message is written for people (raised by the rules in
 *  supabase/migrations with `raise exception … using errcode`). */
const USER_FACING_CODES = new Set(["23514", "P0001", "22023", "42501"]);

/** PostgREST's codes for a missing or rejected JWT. */
const SESSION_CODES = new Set(["PGRST301", "PGRST302", "PGRST303"]);

/** Postgres' own wording for RLS and grant failures, as opposed to a rule's message that
 *  happens to use the same code (the ledger's append-only guard). */
function isPrivilegeMessage(message: string): boolean {
  return (
    message.startsWith("new row violates row-level security") ||
    message.startsWith("permission denied")
  );
}

function record(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null ? (value as Record<string, unknown>) : null;
}

function text(value: unknown): string {
  return typeof value === "string" ? value : "";
}

/**
 * Maps anything a supabase-js call can produce to a `DataError`.
 *
 * @param status The HTTP status from a PostgREST response, when there is one. postgrest-js
 *   reports a failed connection as `status: 0` with an error rather than throwing.
 */
export function toDataError(error: unknown, status?: number): DataError {
  if (error instanceof DataFailure) return error.error;
  if (error instanceof DecodeError) return { kind: "server", detail: error.message };
  if (isConnectionProblem(error, status)) return { kind: "offline" };
  if (status === 401) return { kind: "sessionExpired" };
  if (isAuthError(error)) return { kind: "sessionExpired" };

  const body = record(error);
  if (body) {
    const code = text(body.code);
    const message = text(body.message);
    if (code === "23505") return { kind: "duplicate" };
    if (SESSION_CODES.has(code)) return { kind: "sessionExpired" };
    if (code === "42501" && isPrivilegeMessage(message)) return { kind: "notAllowed" };
    if (USER_FACING_CODES.has(code) && message !== "") return { kind: "refused", message };
    return { kind: "server", detail: code ? `${code}: ${message}` : message };
  }
  return { kind: "server", detail: String(error) };
}

/** No connection: the browser says it's offline, postgrest-js reports status 0, or
 *  `fetch` itself failed (a `TypeError` in every browser). */
function isConnectionProblem(error: unknown, status?: number): boolean {
  // `=== false`: Node's `navigator` (contract tests) has no `onLine` at all.
  if (typeof navigator !== "undefined" && navigator.onLine === false) return true;
  if (status === 0) return true;
  if (error instanceof TypeError) return true;
  return isAuthError(error) && error.status === 0;
}

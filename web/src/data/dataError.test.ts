import { AuthApiError, AuthRetryableFetchError } from "@supabase/supabase-js";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { DataFailure, dataErrorMessage, toDataError, type DataError } from "./dataError";
import { DecodeError } from "./decode";

const pg = (code: string, message: string) => ({ code, message, details: null, hint: null });

afterEach(() => {
  vi.restoreAllMocks();
});

describe("toDataError", () => {
  it("maps Postgres' codes as DataError.from does", () => {
    expect(toDataError(pg("23505", "duplicate key value"), 409)).toEqual({ kind: "duplicate" });
    for (const code of ["PGRST301", "PGRST302", "PGRST303"]) {
      expect(toDataError(pg(code, "JWT expired"), 400)).toEqual({ kind: "sessionExpired" });
    }
    for (const code of ["23514", "P0001", "22023"]) {
      expect(toDataError(pg(code, "This month is settled"), 400)).toEqual({
        kind: "refused",
        message: "This month is settled",
      });
    }
  });

  it("splits 42501 between Postgres' own wording and a rule's message", () => {
    expect(
      toDataError(pg("42501", 'new row violates row-level security policy for table "entry"')),
    ).toEqual({ kind: "notAllowed" });
    expect(toDataError(pg("42501", "permission denied for table member"))).toEqual({
      kind: "notAllowed",
    });
    expect(toDataError(pg("42501", "Ledger rows can’t be changed"))).toEqual({
      kind: "refused",
      message: "Ledger rows can’t be changed",
    });
  });

  it("calls a 401 or an Auth error session-ended", () => {
    expect(toDataError(pg("", "Unauthorized"), 401)).toEqual({ kind: "sessionExpired" });
    expect(toDataError(new AuthApiError("Invalid Refresh Token", 400, undefined))).toEqual({
      kind: "sessionExpired",
    });
  });

  it("calls a failed connection offline", () => {
    // postgrest-js reports it as status 0 with a message, not a throw.
    expect(toDataError(pg("", "TypeError: Failed to fetch"), 0)).toEqual({ kind: "offline" });
    expect(toDataError(new TypeError("Load failed"))).toEqual({ kind: "offline" });
    expect(toDataError(new AuthRetryableFetchError("Failed to fetch", 0))).toEqual({
      kind: "offline",
    });
  });

  it("calls anything offline when the browser is offline", () => {
    vi.spyOn(navigator, "onLine", "get").mockReturnValue(false);
    expect(toDataError(pg("23505", "duplicate"), 409)).toEqual({ kind: "offline" });
  });

  it("calls everything else a server problem", () => {
    expect(toDataError(pg("PGRST204", "Column not found"), 400)).toEqual({
      kind: "server",
      detail: "PGRST204: Column not found",
    });
    expect(toDataError(pg("P0001", ""), 400)).toMatchObject({ kind: "server" });
    expect(toDataError(new DecodeError("entry", "qty"))).toEqual({
      kind: "server",
      detail: "entry.qty is not readable",
    });
    expect(toDataError("boom")).toEqual({ kind: "server", detail: "boom" });
    expect(toDataError(null)).toEqual({ kind: "server", detail: "null" });
  });

  it("passes a DataFailure's error through", () => {
    expect(toDataError(new DataFailure({ kind: "duplicate" }))).toEqual({ kind: "duplicate" });
  });
});

describe("messages", () => {
  it("match DataError.message word for word", () => {
    const cases: [DataError, string][] = [
      [{ kind: "offline" }, "No connection. Changes need the internet."],
      [{ kind: "sessionExpired" }, "Your session ended. Log in again."],
      [{ kind: "refused", message: "This month is settled" }, "This month is settled"],
      [{ kind: "notAllowed" }, "You can’t change that."],
      [{ kind: "duplicate" }, "That already exists."],
      [{ kind: "server", detail: "x" }, "Something went wrong. Pull down to try again."],
    ];
    for (const [error, message] of cases) {
      expect(dataErrorMessage(error)).toBe(message);
      expect(new DataFailure(error).message).toBe(message);
    }
  });
});

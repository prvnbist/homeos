import { describe, expect, it } from "vite-plus/test";
import { LoginFailure, loginErrorMessage, minutesFrom } from "./loginError";

// Same words as LoginError.message in ios/HomeOS/Auth/AuthService.swift.
describe("login error messages", () => {
  it("match the iPhone app word for word", () => {
    expect(loginErrorMessage({ kind: "invalid" })).toBe("That username and code don’t match.");
    expect(loginErrorMessage({ kind: "locked", retryAfter: 900 })).toBe(
      "Too many wrong codes. Try again in 15 min.",
    );
    expect(loginErrorMessage({ kind: "offline" })).toBe(
      "No connection. Check your internet and try again.",
    );
    expect(loginErrorMessage({ kind: "server" })).toBe(
      "Couldn’t log in right now. Try again in a moment.",
    );
  });

  it("round the lock up to whole minutes, never below 1", () => {
    expect(minutesFrom(0)).toBe(1);
    expect(minutesFrom(1)).toBe(1);
    expect(minutesFrom(60)).toBe(1);
    expect(minutesFrom(61)).toBe(2);
    expect(minutesFrom(900)).toBe(15);
  });

  it("travel in a LoginFailure that says what went wrong", () => {
    const failure = new LoginFailure({ kind: "locked", retryAfter: 61 });
    expect(failure).toBeInstanceOf(Error);
    expect(failure.error).toEqual({ kind: "locked", retryAfter: 61 });
    expect(failure.message).toBe("Too many wrong codes. Try again in 2 min.");
  });
});

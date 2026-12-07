// Why a login attempt failed, worded for the Log in screen. Port of `LoginError` in
// ios/HomeOS/Auth/AuthService.swift; the messages must stay word for word the same.

export type LoginError =
  | { kind: "invalid" }
  /** Seconds until the lock ends, as the server reports it. */
  | { kind: "locked"; retryAfter: number }
  | { kind: "offline" }
  | { kind: "server" };

/** Whole minutes, rounded up, never less than 1. */
export function minutesFrom(seconds: number): number {
  return Math.max(1, Math.ceil(seconds / 60));
}

export function loginErrorMessage(error: LoginError): string {
  switch (error.kind) {
    case "invalid":
      return "That username and code don’t match.";
    case "locked":
      return `Too many wrong codes. Try again in ${minutesFrom(error.retryAfter)} min.`;
    case "offline":
      return "No connection. Check your internet and try again.";
    case "server":
      return "Couldn’t log in right now. Try again in a moment.";
  }
}

/** Thrown by the login API and the session; `error` says what went wrong. */
export class LoginFailure extends Error {
  readonly error: LoginError;

  constructor(error: LoginError) {
    super(loginErrorMessage(error));
    this.name = "LoginFailure";
    this.error = error;
  }
}

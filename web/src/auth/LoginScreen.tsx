import { useRef, useState, type FormEvent } from "react";
import { Button } from "../ui/Button";
import { useOnline } from "../ui/useOnline";
import { CODE_LENGTH } from "./codeDigits";
import { CodeInput } from "./CodeInput";
import { LoginFailure, loginErrorMessage, type LoginError } from "./loginError";
import styles from "./LoginScreen.module.css";

type LoginScreenProps = {
  /** Logs in; throws a `LoginFailure` when it can't. */
  onLogin: (username: string, code: string) => Promise<void>;
  /** A message from before this screen, such as "Your session ended. Log in again." */
  notice?: string | null;
};

/** "Log in" from the designs. Port of ios/HomeOS/Auth/LoginView.swift. */
export function LoginScreen({ onLogin, notice = null }: LoginScreenProps) {
  const online = useOnline();
  const [username, setUsername] = useState("");
  const [code, setCode] = useState("");
  const [error, setError] = useState<LoginError | null>(null);
  const [submitting, setSubmitting] = useState(false);
  // The fourth digit and a tap on Log in can land in one render; only the first counts.
  const sending = useRef(false);
  const codeRef = useRef<HTMLInputElement>(null);

  const canSubmit = !submitting && username.trim() !== "" && code.length === CODE_LENGTH;

  async function submit(digits: string) {
    if (sending.current || username.trim() === "" || digits.length !== CODE_LENGTH) return;
    if (!navigator.onLine) {
      setError({ kind: "offline" });
      return;
    }
    sending.current = true;
    setSubmitting(true);
    setError(null);
    try {
      await onLogin(username, digits);
    } catch (failure) {
      setError(failure instanceof LoginFailure ? failure.error : { kind: "server" });
      setCode("");
      // Usually still there from the fourth digit; after a tap on Log in, it moves back.
      codeRef.current?.focus();
    } finally {
      sending.current = false;
      setSubmitting(false);
    }
  }

  function onSubmit(event: FormEvent) {
    event.preventDefault();
    void submit(code);
  }

  const message = error ? loginErrorMessage(error) : notice;

  return (
    <main className={styles.screen}>
      <header className={styles.header}>
        <span className={styles.tile} aria-hidden="true">
          <HouseIcon />
        </span>
        <h1>HomeOS</h1>
        <p className={styles.subtitle}>Log in to your household</p>
      </header>

      <form className={styles.form} onSubmit={onSubmit} noValidate>
        <div className={styles.field}>
          <label htmlFor="login-username" className={styles.label}>
            Username
          </label>
          <input
            id="login-username"
            className={styles.input}
            type="text"
            placeholder="Username"
            autoComplete="username"
            autoCapitalize="none"
            autoCorrect="off"
            spellCheck={false}
            enterKeyHint="next"
            // The first thing to fill in on a screen that has nothing else.
            // oxlint-disable-next-line jsx-a11y/no-autofocus
            autoFocus
            value={username}
            onChange={(event) => setUsername(event.target.value)}
            onKeyDown={(event) => {
              if (event.key !== "Enter") return;
              event.preventDefault();
              codeRef.current?.focus();
            }}
          />
        </div>

        <CodeInput
          value={code}
          inputRef={codeRef}
          readOnly={submitting}
          onChange={(digits) => {
            setCode(digits);
            // Clearing the code after a failure keeps the message; a new digit hides it.
            if (digits !== "") setError(null);
          }}
          onComplete={(digits) => void submit(digits)}
        />

        {message ? (
          <p role="alert" className={styles.message} data-tone="error">
            <AlertIcon />
            {message}
          </p>
        ) : (
          !online && (
            <p role="status" className={styles.message} data-tone="secondary">
              <OfflineIcon />
              {loginErrorMessage({ kind: "offline" })}
            </p>
          )
        )}

        <Button
          type="submit"
          fullWidth
          disabled={!canSubmit}
          aria-busy={submitting || undefined}
          className={styles.submit}
        >
          <span className={submitting ? styles.hidden : undefined}>Log in</span>
          {submitting && <span className={styles.spinner} aria-hidden="true" />}
        </Button>
      </form>

      <p className={styles.footer}>Forgot your code? Ask whoever set up HomeOS.</p>
    </main>
  );
}

function HouseIcon() {
  return (
    <svg viewBox="0 0 24 24" width="36" height="36" fill="none" stroke="currentColor">
      <path
        d="M3.5 10.5 12 3.5l8.5 7M5.5 9v11h13V9M10 20v-6h4v6"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function AlertIcon() {
  return (
    <svg viewBox="0 0 20 20" width="18" height="18" aria-hidden="true">
      <circle cx="10" cy="10" r="9" fill="currentColor" />
      <path d="M10 5.5v5.5" stroke="var(--color-card)" strokeWidth="2" strokeLinecap="round" />
      <circle cx="10" cy="14.5" r="1.2" fill="var(--color-card)" />
    </svg>
  );
}

function OfflineIcon() {
  return (
    <svg viewBox="0 0 20 20" width="18" height="18" fill="none" aria-hidden="true">
      <path
        d="M2.5 7.5a11 11 0 0 1 15 0M5 10.5a7 7 0 0 1 10 0M7.5 13.5a3.5 3.5 0 0 1 5 0M3 3l14 14"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
      />
      <circle cx="10" cy="16.5" r="1.1" fill="currentColor" />
    </svg>
  );
}

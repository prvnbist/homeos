import { useId, useState, type Ref } from "react";
import { CODE_LENGTH, codeDigits } from "./codeDigits";
import styles from "./CodeInput.module.css";

type CodeInputProps = {
  value: string;
  onChange: (digits: string) => void;
  /** Called once the fourth digit is in. */
  onComplete?: (digits: string) => void;
  inputRef?: Ref<HTMLInputElement>;
  /** Read-only rather than disabled while a login is sending, so focus stays put. */
  readOnly?: boolean;
};

/** "4-digit code" from the designs: four boxes drawn over one real input, so the phone's
 *  number pad, paste and one-time-code autofill work. Port of `codeField` in LoginView. */
export function CodeInput({ value, onChange, onComplete, inputRef, readOnly }: CodeInputProps) {
  const id = useId();
  const [focused, setFocused] = useState(false);
  const active = Math.min(value.length, CODE_LENGTH - 1);

  return (
    <div className={styles.field}>
      <label htmlFor={id} className={styles.label}>
        4-digit code
      </label>
      <div className={styles.boxes}>
        {/* No maxLength: it would cut "12 34" to "12 3" before the spaces are dropped. */}
        <input
          ref={inputRef}
          id={id}
          className={styles.input}
          type="text"
          inputMode="numeric"
          autoComplete="one-time-code"
          enterKeyHint="go"
          value={value}
          readOnly={readOnly}
          aria-describedby={`${id}-count`}
          onChange={(event) => {
            const digits = codeDigits(event.target.value);
            onChange(digits);
            if (digits.length === CODE_LENGTH && value.length < CODE_LENGTH) {
              onComplete?.(digits);
            }
          }}
          onFocus={() => setFocused(true)}
          onBlur={() => setFocused(false)}
        />
        {Array.from({ length: CODE_LENGTH }, (_, index) => (
          <span
            key={index}
            aria-hidden="true"
            className={styles.box}
            data-filled={index < value.length || undefined}
            data-active={(focused && index === active) || undefined}
          >
            {index < value.length ? "•" : ""}
          </span>
        ))}
      </div>
      <span id={`${id}-count`} className={styles.visuallyHidden}>
        {value.length} of {CODE_LENGTH} digits entered
      </span>
    </div>
  );
}

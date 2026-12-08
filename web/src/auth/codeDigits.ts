export const CODE_LENGTH = 4;

/** Digits only, at most four: drops spaces, dashes and letters from typing, paste and
 *  autofill alike ("12 34" → "1234"). */
export function codeDigits(value: string): string {
  return value.replace(/\D/g, "").slice(0, CODE_LENGTH);
}

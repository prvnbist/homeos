/** The `?redirect=` target on /login, if it is a path on this site; null otherwise. Refuses
 *  `//host`, `/\host` (browsers read both as another host), schemes and anything that
 *  resolves to another origin. */
export function safeRedirect(value: unknown): string | null {
  if (typeof value !== "string" || !value.startsWith("/")) return null;
  if (value.startsWith("//") || value.startsWith("/\\")) return null;
  const base = "https://homeos.invalid";
  try {
    const url = new URL(value, base);
    if (url.origin !== base) return null;
    return url.pathname + url.search + url.hash;
  } catch {
    return null;
  }
}

import { expect, test, type Page } from "@playwright/test";

// Logs in against the hosted dev project's `login` function. The member comes from
// HOMEOS_E2E_USERNAME and HOMEOS_E2E_CODE, set on the command line for one run and never
// written to a file (SPEC-web-auth decision 3); without them the login tests skip.
const username = process.env.HOMEOS_E2E_USERNAME;
const code = process.env.HOMEOS_E2E_CODE;

/** A username no member has: a wrong code for it moves no account's failure count, so the
 *  5-try lock can never be hit, however often the suite runs. */
const NOBODY = "e2e-nobody";

// No traces in this file: a trace records what was typed, the code included. (Playwright
// allows `trace` only at the top of a file.)
test.use({ trace: "off" });

const usernameField = (page: Page) => page.getByRole("textbox", { name: "Username" });
const codeField = (page: Page) => page.getByRole("textbox", { name: "4-digit code" });
const onLogin = (page: Page) => expect(page.getByText("Log in to your household")).toBeVisible();

async function logIn(page: Page, name: string, digits: string) {
  await usernameField(page).fill(name);
  await usernameField(page).press("Enter");
  // Typed, not filled: the fourth digit is what submits.
  await codeField(page).pressSequentially(digits);
}

test.describe("signed out", () => {
  test("Home and a deep link open Log in", async ({ page }) => {
    await page.goto("/");
    await onLogin(page);
    await expect(page).toHaveURL(/\/login$/);

    await page.goto("/?tab=x");
    await onLogin(page);
    expect(new URL(page.url()).searchParams.get("redirect")).toBe("/?tab=x");
  });

  test("a wrong code says so, and clears the code", async ({ page }) => {
    await page.goto("/login");
    await logIn(page, NOBODY, "0000");

    await expect(page.getByRole("alert")).toHaveText("That username and code don’t match.");
    await expect(codeField(page)).toHaveValue("");
    await expect(codeField(page)).toBeFocused();
  });
});

// Run with --workers=1 when the variables are set. The login function mints each session
// from a one-time token, and Supabase keeps one per user: two logins for the same member at
// once (one per phone profile) can make the first fail with a 500 ("Couldn’t log in…").
test.describe("a member", () => {
  test.skip(
    !username || !code,
    "set HOMEOS_E2E_USERNAME and HOMEOS_E2E_CODE to log in as a test-household member",
  );

  test("logs in, stays in across reloads and offline, and logs out", async ({ page, context }) => {
    await page.goto("/");
    await onLogin(page);
    await logIn(page, username!, code!);

    const signedIn = page.getByText(/^Signed in as .+/);
    await expect(signedIn).toBeVisible();
    await expect(page).toHaveURL(/\/$/);

    await page.reload();
    await expect(signedIn).toBeVisible();

    // Offline once the service worker controls the page: the stored session decides.
    await page.evaluate(() => navigator.serviceWorker.ready);
    await page.reload();
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    await context.setOffline(true);
    await page.reload();
    await expect(signedIn).toBeVisible();
    await expect(page.getByRole("status").filter({ hasText: "You're offline" })).toBeVisible();

    // Log out works offline too.
    await page.getByRole("button", { name: "Log out" }).click();
    await onLogin(page);
    await expect(page).toHaveURL(/\/login$/);
    await context.setOffline(false);

    await page.reload();
    await onLogin(page);
    const stored = await page.evaluate(() => Object.keys(localStorage));
    expect(stored).not.toContain("homeos.member");
    expect(stored).not.toContain("homeos.auth");
  });
});

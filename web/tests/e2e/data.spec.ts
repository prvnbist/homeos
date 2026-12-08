import { expect, test, type Page } from "@playwright/test";

// The read path against the hosted dev project: Home's household card, the saved cache
// read offline, and the cache wiped on logout. Logs in as HOMEOS_E2E_USERNAME with
// HOMEOS_E2E_CODE, set on the command line for one run; without them these tests skip.
// Run with --workers=1 (see auth.spec.ts: two logins for one member at once can fail).
const username = process.env.HOMEOS_E2E_USERNAME;
const code = process.env.HOMEOS_E2E_CODE;

// No traces in this file: a trace records what was typed, the code included.
test.use({ trace: "off" });

/** Whether IndexedDB holds the saved query cache (persistCache.ts: database "homeos",
 *  store "cache", key "homeos.queryCache"). */
function hasSavedCache(page: Page): Promise<boolean> {
  return page.evaluate(
    () =>
      new Promise<boolean>((resolve, reject) => {
        const open = indexedDB.open("homeos");
        open.onerror = () => reject(open.error);
        open.onupgradeneeded = () => open.result.createObjectStore("cache");
        open.onsuccess = () => {
          const db = open.result;
          if (!db.objectStoreNames.contains("cache")) {
            db.close();
            resolve(false);
            return;
          }
          const read = db.transaction("cache").objectStore("cache").get("homeos.queryCache");
          read.onerror = () => reject(read.error);
          read.onsuccess = () => {
            db.close();
            resolve(read.result !== undefined);
          };
        };
      }),
  );
}

test.describe("a member's household", () => {
  test.skip(
    !username || !code,
    "set HOMEOS_E2E_USERNAME and HOMEOS_E2E_CODE to log in as a test-household member",
  );

  test("loads, reads from the cache offline, and is wiped on logout", async ({ page, context }) => {
    await page.goto("/login");
    const usernameField = page.getByRole("textbox", { name: "Username" });
    await usernameField.fill(username!);
    await usernameField.press("Enter");
    await page.getByRole("textbox", { name: "4-digit code" }).pressSequentially(code!);

    const household = page.getByRole("region", { name: "Test Home" });
    await expect(household).toBeVisible();
    await expect(household.getByRole("listitem")).toHaveCount(2);

    // Offline once the service worker controls the page and the cache is saved.
    await page.evaluate(() => navigator.serviceWorker.ready);
    await page.reload();
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    await expect(household).toBeVisible();
    await expect.poll(() => hasSavedCache(page)).toBe(true);

    await context.setOffline(true);
    await page.reload();
    await expect(household).toBeVisible();
    await expect(household.getByRole("listitem")).toHaveCount(2);
    await expect(page.getByRole("status").filter({ hasText: "You're offline" })).toBeVisible();

    // Log out offline: the next offline reload shows Log in, with nothing saved.
    await page.getByRole("button", { name: "Log out" }).click();
    await expect(page.getByText("Log in to your household")).toBeVisible();
    await page.reload();
    await expect(page.getByText("Log in to your household")).toBeVisible();
    expect(await hasSavedCache(page)).toBe(false);
    await context.setOffline(false);
  });
});

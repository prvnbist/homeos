import { expect, test, type Page } from "@playwright/test";

/** Collects console errors and uncaught exceptions for the rest of the test. */
function trackErrors(page: Page) {
  const errors: string[] = [];
  page.on("console", (message) => {
    if (message.type() === "error") errors.push(message.text());
  });
  page.on("pageerror", (error) => errors.push(error.message));
  return errors;
}

/** Loads the app until its service worker controls the page. */
async function loadControlled(page: Page) {
  await page.goto("/");
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.reload();
  await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
}

test("the shell loads with no errors and no sideways scroll", async ({ page }) => {
  const errors = trackErrors(page);
  await page.goto("/");

  await expect(page.getByRole("heading", { name: "HomeOS", level: 1 })).toBeVisible();
  const overflow = await page.evaluate(
    () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
  );
  expect(overflow).toBe(0);
  expect(errors).toEqual([]);
});

test("the iPhone install hint shows only on the iPhone profile", async ({ page, browserName }) => {
  await page.goto("/");
  const hint = page.getByRole("status").filter({ hasText: "Add to Home Screen" });
  await expect(hint).toHaveCount(browserName === "webkit" ? 1 : 0);
});

test("unknown pages show the not-found page", async ({ page }) => {
  await page.goto("/nope");
  await expect(page.getByRole("heading", { name: "Page not found" })).toBeVisible();
  await page.getByRole("link", { name: "Go to Home" }).click();
  await expect(page.getByRole("heading", { name: "HomeOS", level: 1 })).toBeVisible();
});

test("offline, the installed shell still opens, deep links included", async ({ page, context }) => {
  await loadControlled(page);
  await context.setOffline(true);

  // The iPhone profile also shows the iOS install hint, so pick the banner by its text.
  const offlineBanner = page.getByRole("status").filter({ hasText: "You're offline" });

  // Signed out, Home is Log in, which has its own offline line instead of the banner.
  await page.reload();
  await expect(page.getByRole("heading", { name: "HomeOS", level: 1 })).toBeVisible();
  await expect(
    page.getByRole("status").filter({ hasText: "No connection. Check your internet" }),
  ).toBeVisible();
  await expect(offlineBanner).toHaveCount(0);

  await page.goto("/anything/deep");
  await expect(page.getByRole("heading", { name: "Page not found" })).toBeVisible();
  await expect(offlineBanner).toBeVisible();

  await context.setOffline(false);
  await expect(offlineBanner).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Page not found" })).toBeVisible();
});

test("Chrome finds nothing stopping installation", async ({ page, browserName }) => {
  test.skip(browserName !== "chromium", "installability is a Chrome DevTools check");
  await loadControlled(page);

  const cdp = await page.context().newCDPSession(page);
  const { installabilityErrors } = await cdp.send("Page.getInstallabilityErrors");
  expect(installabilityErrors).toEqual([]);

  const { url } = await cdp.send("Page.getAppManifest");
  expect(url).toMatch(/\/manifest\.webmanifest$/);
});

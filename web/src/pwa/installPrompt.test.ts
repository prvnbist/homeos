import { describe, expect, it, vi } from "vite-plus/test";
import { createInstallPromptStore } from "./installPrompt";

function fakeBeforeInstallPrompt(outcome: "accepted" | "dismissed") {
  const event = new Event("beforeinstallprompt", { cancelable: true });
  const prompt = vi.fn(async () => {});
  Object.assign(event, { prompt, userChoice: Promise.resolve({ outcome, platform: "web" }) });
  return { event, prompt };
}

describe("install prompt store", () => {
  it("can't install until the browser offers it", () => {
    const store = createInstallPromptStore(new EventTarget());
    expect(store.canInstall()).toBe(false);
  });

  it("keeps the browser's offer instead of letting it show its own banner", () => {
    const target = new EventTarget();
    const store = createInstallPromptStore(target);
    const { event } = fakeBeforeInstallPrompt("accepted");
    target.dispatchEvent(event);
    expect(event.defaultPrevented).toBe(true);
    expect(store.canInstall()).toBe(true);
  });

  it("shows the browser's install dialog once and reports the choice", async () => {
    const target = new EventTarget();
    const store = createInstallPromptStore(target);
    const { event, prompt } = fakeBeforeInstallPrompt("dismissed");
    target.dispatchEvent(event);

    await expect(store.promptInstall()).resolves.toBe("dismissed");
    expect(prompt).toHaveBeenCalledOnce();
    expect(store.canInstall()).toBe(false);
    await expect(store.promptInstall()).resolves.toBe("unavailable");
  });

  it("forgets the offer once the app is installed, and tells subscribers", () => {
    const target = new EventTarget();
    const store = createInstallPromptStore(target);
    const listener = vi.fn();
    store.subscribe(listener);
    target.dispatchEvent(fakeBeforeInstallPrompt("accepted").event);
    target.dispatchEvent(new Event("appinstalled"));
    expect(store.canInstall()).toBe(false);
    expect(listener).toHaveBeenCalledTimes(2);
  });
});

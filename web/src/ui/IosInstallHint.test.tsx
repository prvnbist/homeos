import { render, screen } from "@testing-library/react";
import { userEvent } from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { isIosSafari } from "../pwa/platform";
import { IosInstallHint } from "./IosInstallHint";

const UA = {
  iPhoneSafari:
    "Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Mobile/15E148 Safari/604.1",
  iPhoneChrome:
    "Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/143.0 Mobile/15E148 Safari/604.1",
  iPhoneFirefox:
    "Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/146.0 Mobile/15E148 Safari/605.1.15",
  iPadSafari:
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Safari/605.1.15",
  macSafari:
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Safari/605.1.15",
  androidChrome:
    "Mozilla/5.0 (Linux; Android 16; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0 Mobile Safari/537.36",
};

function setDevice(userAgent: string, { standalone = false, touchPoints = 5 } = {}) {
  vi.spyOn(navigator, "userAgent", "get").mockReturnValue(userAgent);
  // jsdom defines neither, so set them on the instance.
  Object.defineProperty(navigator, "maxTouchPoints", { configurable: true, value: touchPoints });
  Object.defineProperty(navigator, "standalone", { configurable: true, value: standalone });
}

afterEach(() => {
  vi.restoreAllMocks();
  localStorage.clear();
});

describe("isIosSafari", () => {
  it.each([
    ["iPhone Safari", UA.iPhoneSafari, 5, true],
    ["iPad Safari (desktop-style UA, touch screen)", UA.iPadSafari, 5, true],
    ["iPhone Chrome", UA.iPhoneChrome, 5, false],
    ["iPhone Firefox", UA.iPhoneFirefox, 5, false],
    ["Mac Safari (no touch)", UA.macSafari, 0, false],
    ["Android Chrome", UA.androidChrome, 5, false],
  ])("%s → %s", (_name, userAgent, touchPoints, expected) => {
    expect(isIosSafari(userAgent, touchPoints)).toBe(expected);
  });
});

describe("IosInstallHint", () => {
  it("tells iPhone Safari users how to add HomeOS to the Home Screen", () => {
    setDevice(UA.iPhoneSafari);
    render(<IosInstallHint />);
    expect(screen.getByRole("status")).toHaveTextContent(
      "Install HomeOS: tap Share, then Add to Home Screen.",
    );
  });

  it("stays hidden once HomeOS is opened from the Home Screen", () => {
    setDevice(UA.iPhoneSafari, { standalone: true });
    render(<IosInstallHint />);
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });

  it("stays hidden in other browsers", () => {
    setDevice(UA.androidChrome);
    render(<IosInstallHint />);
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });

  it("never comes back after it's dismissed", async () => {
    setDevice(UA.iPhoneSafari);
    const { unmount } = render(<IosInstallHint />);
    await userEvent.click(screen.getByRole("button", { name: "Dismiss" }));
    expect(screen.queryByRole("status")).not.toBeInTheDocument();

    unmount();
    render(<IosInstallHint />);
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });
});

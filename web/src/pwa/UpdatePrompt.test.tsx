import { render, screen } from "@testing-library/react";
import { userEvent } from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vite-plus/test";
import { UpdatePrompt } from "./UpdatePrompt";

const sw = vi.hoisted(() => ({
  needRefresh: false,
  updateServiceWorker: vi.fn(async () => {}),
}));

vi.mock("virtual:pwa-register/react", () => ({
  useRegisterSW: () => ({
    needRefresh: [sw.needRefresh, () => {}],
    offlineReady: [false, () => {}],
    updateServiceWorker: sw.updateServiceWorker,
  }),
}));

beforeEach(() => {
  sw.needRefresh = false;
  sw.updateServiceWorker.mockClear();
});

describe("UpdatePrompt", () => {
  it("stays hidden while the running version is current", () => {
    render(<UpdatePrompt />);
    expect(screen.queryByRole("button", { name: "Reload" })).not.toBeInTheDocument();
  });

  it("activates the waiting service worker when Reload is tapped", async () => {
    sw.needRefresh = true;
    render(<UpdatePrompt />);
    await userEvent.click(screen.getByRole("button", { name: "Reload" }));
    expect(sw.updateServiceWorker).toHaveBeenCalledOnce();
  });
});

import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { ErrorBanner } from "./ErrorBanner";
import { createBannerStore } from "./bannerStore";

afterEach(() => vi.useRealTimers());

describe("ErrorBanner", () => {
  it("shows the error as an alert, until dismissed", async () => {
    const store = createBannerStore();
    render(<ErrorBanner store={store} />);
    expect(screen.queryByRole("alert")).toBeNull();

    act(() => store.showError({ kind: "refused", message: "This month is settled." }));
    expect(screen.getByRole("alert")).toHaveTextContent("This month is settled.");
    await userEvent.click(screen.getByRole("button", { name: "Dismiss" }));
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("clears itself after 6 seconds; a new error replaces the old and restarts the clock", () => {
    vi.useFakeTimers();
    const store = createBannerStore();
    render(<ErrorBanner store={store} />);
    const wait = (ms: number) =>
      act(() => {
        vi.advanceTimersByTime(ms);
      });
    act(() => store.showError({ kind: "duplicate" }));
    wait(4000);
    act(() => store.showError({ kind: "notAllowed" }));
    expect(screen.getByRole("alert")).toHaveTextContent("You can’t change that.");
    expect(screen.getAllByRole("alert")).toHaveLength(1);
    wait(4000);
    expect(screen.getByRole("alert")).toBeInTheDocument();
    wait(2000);
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("never shows a session that ended (Log in says it)", () => {
    const store = createBannerStore();
    render(<ErrorBanner store={store} />);
    act(() => store.showError({ kind: "sessionExpired" }));
    expect(screen.queryByRole("alert")).toBeNull();
  });
});

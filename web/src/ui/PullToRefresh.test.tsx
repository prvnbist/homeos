import { act, fireEvent, render, renderHook, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { PULL_THRESHOLD, PullToRefresh } from "./PullToRefresh";
import { useRequiresConnection } from "./useRequiresConnection";

afterEach(() => {
  vi.restoreAllMocks();
  window.scrollY = 0;
});

function setup(onRefresh: () => Promise<unknown> = async () => {}) {
  const refresh = vi.fn(onRefresh);
  render(
    <PullToRefresh onRefresh={refresh}>
      <p>Content</p>
    </PullToRefresh>,
  );
  return { refresh, area: screen.getByText("Content").parentElement! };
}

function pull(area: HTMLElement, by: number) {
  fireEvent.touchStart(area, { touches: [{ clientY: 100 }] });
  fireEvent.touchMove(area, { touches: [{ clientY: 100 + by / 2 }] });
  fireEvent.touchMove(area, { touches: [{ clientY: 100 + by }] });
  fireEvent.touchEnd(area, { touches: [] });
}

describe("PullToRefresh", () => {
  it("refreshes after a pull past 64 px, showing a spinner until it settles", async () => {
    let finish = () => {};
    const { refresh, area } = setup(() => new Promise<void>((resolve) => (finish = resolve)));
    act(() => pull(area, PULL_THRESHOLD + 1));
    expect(refresh).toHaveBeenCalledTimes(1);
    expect(screen.getByRole("status")).toHaveTextContent("Refreshing");

    // A second pull while refreshing does nothing.
    act(() => pull(area, 200));
    expect(refresh).toHaveBeenCalledTimes(1);

    await act(async () => finish());
    expect(screen.getByRole("status")).toHaveTextContent("");
  });

  it("does nothing for a short pull, an upward swipe, mid-scroll or offline", () => {
    const { refresh, area } = setup();
    act(() => pull(area, PULL_THRESHOLD - 1));
    act(() => pull(area, -200));
    window.scrollY = 120;
    act(() => pull(area, 300));
    window.scrollY = 0;
    vi.spyOn(navigator, "onLine", "get").mockReturnValue(false);
    act(() => void window.dispatchEvent(new Event("offline")));
    act(() => pull(area, 300));
    expect(refresh).not.toHaveBeenCalled();
  });

  it("settles even when the refresh fails", async () => {
    const { area } = setup(() => Promise.reject(new Error("no")));
    await act(async () => pull(area, 200));
    expect(screen.getByRole("status")).toHaveTextContent("");
  });
});

describe("useRequiresConnection", () => {
  it("disables writing controls while offline", () => {
    const { result } = renderHook(() => useRequiresConnection());
    expect(result.current).toEqual({ disabled: false });
    vi.spyOn(navigator, "onLine", "get").mockReturnValue(false);
    act(() => void window.dispatchEvent(new Event("offline")));
    expect(result.current).toEqual({ disabled: true });
  });
});

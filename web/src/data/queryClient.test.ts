import { focusManager, onlineManager, QueryObserver } from "@tanstack/react-query";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { DataFailure } from "./dataError";
import { createQueryClient, shouldRetry, startNetworkManagers } from "./queryClient";

afterEach(() => {
  vi.restoreAllMocks();
  onlineManager.setOnline(true);
  focusManager.setFocused(undefined);
});

describe("shouldRetry", () => {
  it("retries an unexpected failure twice, never one that would fail again", () => {
    const server = new DataFailure({ kind: "server", detail: "x" });
    expect(shouldRetry(0, server)).toBe(true);
    expect(shouldRetry(1, server)).toBe(true);
    expect(shouldRetry(2, server)).toBe(false);
    for (const error of [
      { kind: "offline" },
      { kind: "sessionExpired" },
      { kind: "refused", message: "No" },
      { kind: "notAllowed" },
      { kind: "duplicate" },
    ] as const) {
      expect(shouldRetry(0, new DataFailure(error))).toBe(false);
    }
  });
});

describe("the query client", () => {
  it("refreshes on mount, focus and reconnect, never on a timer", () => {
    const options = createQueryClient().getDefaultOptions().queries;
    expect(options).toMatchObject({
      staleTime: 0,
      gcTime: Infinity,
      networkMode: "online",
      refetchOnWindowFocus: true,
      refetchOnReconnect: true,
      refetchInterval: false,
    });
  });

  it("offline, shows the data it has and makes no request; back online, it fetches", async () => {
    onlineManager.setOnline(false);
    const client = createQueryClient();
    // As QueryClientProvider does: follow the online and focus managers.
    client.mount();
    client.setQueryData(["household", "h"], "saved");
    const queryFn = vi.fn(async () => "fresh");
    const observer = new QueryObserver(client, { queryKey: ["household", "h"], queryFn });
    const results: unknown[] = [];
    const stop = observer.subscribe((result) => results.push(result.data));

    expect(observer.getCurrentResult()).toMatchObject({
      data: "saved",
      fetchStatus: "paused",
      error: null,
    });
    expect(queryFn).not.toHaveBeenCalled();

    onlineManager.setOnline(true);
    await vi.waitFor(() => expect(client.getQueryData(["household", "h"])).toBe("fresh"));
    expect(queryFn).toHaveBeenCalledTimes(1);
    stop();
    client.unmount();
  });
});

describe("startNetworkManagers", () => {
  it("starts from navigator.onLine and follows the page's visibility", () => {
    vi.spyOn(navigator, "onLine", "get").mockReturnValue(false);
    startNetworkManagers();
    expect(onlineManager.isOnline()).toBe(false);

    const visibility = vi.spyOn(document, "visibilityState", "get").mockReturnValue("hidden");
    document.dispatchEvent(new Event("visibilitychange"));
    expect(focusManager.isFocused()).toBe(false);
    visibility.mockReturnValue("visible");
    window.dispatchEvent(new Event("focus"));
    expect(focusManager.isFocused()).toBe(true);
  });
});

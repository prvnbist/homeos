// How every write ends, as iOS's repositories do: whether or not the server accepted it,
// re-fetch what it touched (awaited, so the screen shows what the server kept), then
// return or rethrow. Refetching cancels a fetch already running for those keys, so data
// from before the write never lands after it (iOS's `stale` flag).
import type { QueryClient, QueryKey } from "@tanstack/react-query";
import { DataFailure, toDataError } from "./dataError";

export async function writing<T>(
  queryClient: QueryClient,
  keys: readonly QueryKey[],
  write: () => Promise<T>,
): Promise<T> {
  const refresh = () =>
    Promise.all(
      keys.map((queryKey) => queryClient.invalidateQueries({ queryKey }, { cancelRefetch: true })),
    );
  try {
    const result = await write();
    await refresh();
    return result;
  } catch (error) {
    await refresh();
    throw error instanceof DataFailure ? error : new DataFailure(toDataError(error));
  }
}

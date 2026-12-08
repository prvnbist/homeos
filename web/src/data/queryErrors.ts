// Reading a query's failure as a DataError, and reporting failed refreshes in the banner.
import { useEffect } from "react";
import { showError } from "../ui/bannerStore";
import { toDataError, type DataError } from "./dataError";

/** The query's error as a `DataError`, or null. */
export function queryError(error: unknown): DataError | null {
  return error === null || error === undefined ? null : toDataError(error);
}

/**
 * A refresh that fails while the screen still shows earlier data goes to the error banner,
 * as iOS shows `state.error` over kept data. A first load that fails is the screen's to
 * show (with Retry), not the banner's.
 */
export function useRefreshErrorBanner(query: {
  error: unknown;
  data: unknown;
  errorUpdatedAt: number;
}): void {
  const { error, data, errorUpdatedAt } = query;
  const failedRefresh = error !== null && data !== undefined;
  // Once per failure: `error` and `errorUpdatedAt` change with each one.
  useEffect(() => {
    if (failedRefresh) showError(toDataError(error));
  }, [failedRefresh, error, errorUpdatedAt]);
}

import { useOnline } from "./useOnline";

/** For a control that writes to the server: disabled while offline, as iOS's
 *  `requiresConnection()`. Spread onto the control: `<Button {...useRequiresConnection()}>`.
 *  A write attempted anyway still fails with the offline message before any request. */
export function useRequiresConnection(): { disabled: boolean } {
  return { disabled: !useOnline() };
}

import { createFileRoute, redirect } from "@tanstack/react-router";
import { useSessionState } from "../auth/useSession";
import { safeRedirect } from "../auth/redirect";
import { Banner } from "../ui/Banner";

interface LoginSearch {
  /** Where to go after logging in; only paths on this site are kept. */
  redirect?: string;
}

export const Route = createFileRoute("/login")({
  validateSearch: (search: Record<string, unknown>): LoginSearch => ({
    redirect: safeRedirect(search.redirect) ?? undefined,
  }),
  beforeLoad: ({ context, search }) => {
    if (context.session.getState().member) {
      // Checked again where it is used: the router keeps a search value that
      // validateSearch dropped.
      throw redirect({ href: safeRedirect(search.redirect) ?? "/" });
    }
  },
  component: Login,
});

/** Placeholder until T04 brings the Log in screen. */
function Login() {
  const { notice } = useSessionState();
  return (
    <main>
      <h1>Log in</h1>
      {notice && <Banner tone="error">{notice}</Banner>}
    </main>
  );
}

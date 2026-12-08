import { createFileRoute, redirect, useNavigate } from "@tanstack/react-router";
import { LoginScreen } from "../auth/LoginScreen";
import { safeRedirect } from "../auth/redirect";
import { useSession, useSessionState } from "../auth/useSession";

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

function Login() {
  const session = useSession();
  const { notice } = useSessionState();
  const search = Route.useSearch();
  const navigate = useNavigate();

  async function login(username: string, code: string) {
    await session.login(username, code);
    await navigate({ href: safeRedirect(search.redirect) ?? "/", replace: true });
  }

  return <LoginScreen onLogin={login} notice={notice} />;
}

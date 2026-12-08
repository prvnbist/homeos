import { createMemoryHistory, RouterProvider } from "@tanstack/react-router";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it } from "vite-plus/test";
import { AuthProvider } from "./auth/AuthProvider";
import { SESSION_ENDED_MESSAGE } from "./auth/session";
import { createAppRouter } from "./router";
import { dataHarness } from "./test/dataHarness";
import { fakeSession, memoryStorage, signedInStorage } from "./test/fakeSession";

function renderAt(path: string, { signedIn }: { signedIn: boolean }) {
  const data = dataHarness();
  const { session, auth, storage } = fakeSession(signedIn ? signedInStorage() : memoryStorage(), {
    onLogout: data.onLogout,
  });
  session.restore();
  const router = createAppRouter(session, createMemoryHistory({ initialEntries: [path] }));
  render(
    <AuthProvider session={session} router={router}>
      {data.wrap(<RouterProvider router={router} />)}
    </AuthProvider>,
  );
  return { router, session, auth, storage };
}

const at = (router: ReturnType<typeof renderAt>["router"]) => router.state.location.href;

describe("signed out", () => {
  it("sends Home to Log in without a redirect", async () => {
    const { router } = renderAt("/", { signedIn: false });
    expect(await screen.findByText("Log in to your household")).toBeInTheDocument();
    expect(at(router)).toBe("/login");
  });

  it("remembers where it was going in ?redirect=", async () => {
    // Home is the only guarded route so far; with a query it is not the default target.
    const { router } = renderAt("/?tab=x", { signedIn: false });
    await screen.findByText("Log in to your household");
    expect(router.state.location.pathname).toBe("/login");
    expect(router.state.location.search).toEqual({ redirect: "/?tab=x" });
  });

  it("logs in through the screen and goes where it was going", async () => {
    const { router, session } = renderAt("/?tab=x", { signedIn: false });
    await userEvent.type(await screen.findByRole("textbox", { name: "Username" }), "test-a");
    await userEvent.type(screen.getByRole("textbox", { name: "4-digit code" }), "1234");

    expect(await screen.findByText("Signed in as Test A")).toBeInTheDocument();
    expect(at(router)).toBe("/?tab=x");
    expect(session.getState().member?.username).toBe("test-a");
  });

  it("still shows the not-found page", async () => {
    renderAt("/nope", { signedIn: false });
    expect(await screen.findByRole("heading", { name: "Page not found" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Go to Home" })).toHaveAttribute("href", "/");
  });
});

describe("signed in", () => {
  it("shows Home with the member's name", async () => {
    renderAt("/", { signedIn: true });
    expect(await screen.findByText("Signed in as Test A")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "HomeOS" })).toBeInTheDocument();
  });

  it("sends Log in to Home, or to a remembered path on this site", async () => {
    const home = renderAt("/login", { signedIn: true });
    await screen.findByText("Signed in as Test A");
    expect(at(home.router)).toBe("/");
  });

  it("follows a same-site redirect and refuses others", async () => {
    const kept = renderAt("/login?redirect=%2Fnope%3Fa%3D1", { signedIn: true });
    await waitFor(() => expect(at(kept.router)).toBe("/nope?a=1"));

    for (const target of ["//evil.example", "https://evil.example/", "/\\evil.example"]) {
      const refused = renderAt(`/login?redirect=${encodeURIComponent(target)}`, {
        signedIn: true,
      });
      await waitFor(() => expect(at(refused.router)).toBe("/"));
    }
  });

  it("logs out to Log in and clears what was stored", async () => {
    const { router, storage, auth } = renderAt("/", { signedIn: true });
    await userEvent.click(await screen.findByRole("button", { name: "Log out" }));

    expect(await screen.findByText("Log in to your household")).toBeInTheDocument();
    expect(at(router)).toBe("/login");
    expect(storage.map.size).toBe(0);
    expect(auth.signOut).toHaveBeenCalledWith({ scope: "local" });
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("drops to Log in with the message when the server ends the session", async () => {
    const { router, session, auth } = renderAt("/", { signedIn: true });
    session.start(new EventTarget());
    await screen.findByText("Signed in as Test A");

    auth.emit("SIGNED_OUT");
    expect(await screen.findByRole("alert")).toHaveTextContent(SESSION_ENDED_MESSAGE);
    expect(at(router)).toBe("/login");
  });
});

import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vite-plus/test";
import { LoginFailure } from "./loginError";
import { LoginScreen } from "./LoginScreen";

function setOnline(online: boolean) {
  vi.spyOn(navigator, "onLine", "get").mockReturnValue(online);
  act(() => {
    window.dispatchEvent(new Event(online ? "online" : "offline"));
  });
}

function deferred() {
  let resolve!: () => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<void>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

const usernameField = () => screen.getByRole("textbox", { name: "Username" });
const codeField = () => screen.getByRole("textbox", { name: "4-digit code" });
const loginButton = () => screen.getByRole("button", { name: "Log in" });

afterEach(() => {
  vi.restoreAllMocks();
});

describe("LoginScreen", () => {
  it("shows the header, fields and footer, with the username focused", () => {
    render(<LoginScreen onLogin={vi.fn()} />);
    expect(screen.getByRole("heading", { name: "HomeOS" })).toBeInTheDocument();
    expect(screen.getByText("Log in to your household")).toBeInTheDocument();
    expect(screen.getByText("Forgot your code? Ask whoever set up HomeOS.")).toBeInTheDocument();

    const username = usernameField();
    expect(username).toHaveFocus();
    expect(username).toHaveAttribute("autocomplete", "username");
    expect(username).toHaveAttribute("autocapitalize", "none");
    expect(username).toHaveAttribute("spellcheck", "false");
  });

  it("moves from the username to the code on Enter", async () => {
    const onLogin = vi.fn();
    render(<LoginScreen onLogin={onLogin} />);
    await userEvent.type(usernameField(), "test-a{Enter}");
    expect(codeField()).toHaveFocus();
    expect(onLogin).not.toHaveBeenCalled();
  });

  it("enables Log in only with a username and four digits", async () => {
    render(<LoginScreen onLogin={vi.fn(() => new Promise<void>(() => {}))} />);
    expect(loginButton()).toBeDisabled();
    await userEvent.type(usernameField(), "   ");
    await userEvent.type(codeField(), "123");
    expect(loginButton()).toBeDisabled();
    await userEvent.clear(usernameField());
    await userEvent.type(usernameField(), "test-a");
    expect(loginButton()).toBeDisabled();
  });

  it("submits once on the fourth digit, with a spinner, and ignores a second tap", async () => {
    const pending = deferred();
    const onLogin = vi.fn(() => pending.promise);
    render(<LoginScreen onLogin={onLogin} />);
    await userEvent.type(usernameField(), "test-a");
    await userEvent.type(codeField(), "1234");

    expect(onLogin).toHaveBeenCalledExactlyOnceWith("test-a", "1234");
    const button = loginButton();
    expect(button).toBeDisabled();
    expect(button).toHaveAttribute("aria-busy", "true");
    await userEvent.click(button);
    expect(onLogin).toHaveBeenCalledTimes(1);

    await act(async () => pending.resolve());
    expect(loginButton()).not.toHaveAttribute("aria-busy");
  });

  it("submits with the button when the code was already in", async () => {
    const onLogin = vi.fn(async () => {
      throw new LoginFailure({ kind: "invalid" });
    });
    render(<LoginScreen onLogin={onLogin} />);
    // Code first: the fourth digit can't submit without a username.
    await userEvent.type(codeField(), "1234");
    expect(onLogin).not.toHaveBeenCalled();
    await userEvent.type(usernameField(), "test-a");
    await userEvent.click(loginButton());
    expect(onLogin).toHaveBeenCalledExactlyOnceWith("test-a", "1234");
  });

  it("shows the failure, clears the code and focuses it until a digit is typed", async () => {
    render(
      <LoginScreen
        onLogin={async () => {
          throw new LoginFailure({ kind: "locked", retryAfter: 61 });
        }}
      />,
    );
    await userEvent.type(usernameField(), "test-a");
    await userEvent.type(codeField(), "0000");

    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too many wrong codes. Try again in 2 min.",
    );
    expect(codeField()).toHaveValue("");
    await waitFor(() => expect(codeField()).toHaveFocus());

    await userEvent.type(codeField(), "1");
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("calls an unexpected failure a server problem", async () => {
    render(
      <LoginScreen
        onLogin={async () => {
          throw new Error("boom");
        }}
      />,
    );
    await userEvent.type(usernameField(), "test-a");
    await userEvent.type(codeField(), "1234");
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t log in right now. Try again in a moment.",
    );
  });

  it("says it's offline, and refuses to send while offline", async () => {
    const onLogin = vi.fn();
    render(<LoginScreen onLogin={onLogin} />);
    setOnline(false);
    expect(screen.getByRole("status")).toHaveTextContent(
      "No connection. Check your internet and try again.",
    );

    await userEvent.type(usernameField(), "test-a");
    await userEvent.type(codeField(), "1234");
    expect(onLogin).not.toHaveBeenCalled();
    expect(screen.getByRole("alert")).toHaveTextContent(
      "No connection. Check your internet and try again.",
    );
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });

  it("shows a notice such as the session-ended message", () => {
    render(<LoginScreen onLogin={vi.fn()} notice="Your session ended. Log in again." />);
    expect(screen.getByRole("alert")).toHaveTextContent("Your session ended. Log in again.");
  });
});

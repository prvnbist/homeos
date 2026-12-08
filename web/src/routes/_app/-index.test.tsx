import { onlineManager } from "@tanstack/react-query";
import { createMemoryHistory, RouterProvider } from "@tanstack/react-router";
import { act, render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it } from "vite-plus/test";
import { AuthProvider } from "../../auth/AuthProvider";
import { createAppRouter } from "../../router";
import { dataHarness, jsonReply, tablesReply, type Reply } from "../../test/dataHarness";
import { fakeSession, signedInStorage, testMember } from "../../test/fakeSession";
import { banners } from "../../ui/bannerStore";

const OTHER = "0a7d6c3e-1b2f-4e5a-8c9d-0e1f2a3b4c5d";
const household = {
  household: [{ id: testMember.householdId, name: "Test Home" }],
  member: [
    {
      id: testMember.id,
      household_id: testMember.householdId,
      username: "test-a",
      display_name: "Test A",
    },
    { id: OTHER, household_id: testMember.householdId, username: "test-b", display_name: "Test B" },
  ],
};
const serverDown: Reply = () => jsonReply({ code: "XX000", message: "boom" }, 500);

afterEach(() => {
  onlineManager.setOnline(true);
  banners.dismiss();
});

function renderHome(reply: Reply) {
  const data = dataHarness(reply);
  const { session } = fakeSession(signedInStorage(), { onLogout: data.onLogout });
  session.restore();
  const router = createAppRouter(session, createMemoryHistory({ initialEntries: ["/"] }));
  render(
    <AuthProvider session={session} router={router}>
      {data.wrap(<RouterProvider router={router} />)}
    </AuthProvider>,
  );
  return data;
}

describe("Home", () => {
  it("shows the household and its members, You for me", async () => {
    renderHome(tablesReply(household));
    const card = await screen.findByRole("region", { name: "Test Home" });
    expect(
      within(card)
        .getAllByRole("listitem")
        .map((item) => item.textContent),
    ).toEqual(["You", "Test B"]);
    expect(screen.getByText("Signed in as Test A")).toBeInTheDocument();
  });

  it("shows a placeholder while the first load runs", async () => {
    renderHome(tablesReply(household));
    expect(await screen.findByRole("region", { name: "Household" })).toHaveAttribute(
      "aria-busy",
      "true",
    );
    await screen.findByRole("region", { name: "Test Home" });
  });

  it("shows a failed first load with Retry, which tries again", async () => {
    const data = renderHome(serverDown);
    expect(
      await screen.findByText("Something went wrong. Pull down to try again.", undefined, {
        timeout: 8000,
      }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("alert")).toBeNull();

    data.handler.reply = tablesReply(household);
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(await screen.findByRole("region", { name: "Test Home" })).toBeInTheDocument();
  }, 15_000);

  it("keeps the data and shows the banner when a refresh fails", async () => {
    const data = renderHome(tablesReply(household));
    await screen.findByRole("region", { name: "Test Home" });
    data.handler.reply = serverDown;
    await act(() => data.queryClient.refetchQueries());
    expect(await screen.findByRole("alert", undefined, { timeout: 8000 })).toHaveTextContent(
      "Something went wrong.",
    );
    expect(screen.getByRole("region", { name: "Test Home" })).toBeInTheDocument();
  }, 15_000);

  it("offline with nothing saved, says it will load when back online", async () => {
    onlineManager.setOnline(false);
    const data = renderHome(tablesReply(household));
    expect(await screen.findByText(/will load when you’re back online/)).toBeInTheDocument();
    expect(data.fetch).not.toHaveBeenCalled();
  });
});

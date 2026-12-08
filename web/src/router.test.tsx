import { createMemoryHistory, RouterProvider } from "@tanstack/react-router";
import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vite-plus/test";
import { createAppRouter } from "./router";

function renderAt(path: string) {
  const router = createAppRouter(createMemoryHistory({ initialEntries: [path] }));
  render(<RouterProvider router={router} />);
}

describe("routes", () => {
  it("shows the blank Home at /", async () => {
    renderAt("/");
    expect(await screen.findByRole("heading", { name: "HomeOS" })).toBeInTheDocument();
  });

  it("shows the not-found page for an unknown path", async () => {
    renderAt("/nope");
    expect(await screen.findByRole("heading", { name: "Page not found" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Go to Home" })).toHaveAttribute("href", "/");
  });
});

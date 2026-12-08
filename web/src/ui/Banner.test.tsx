import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vite-plus/test";
import { Banner } from "./Banner";

describe("Banner", () => {
  it("announces info politely as a status", () => {
    render(<Banner>You're offline</Banner>);
    expect(screen.getByRole("status")).toHaveTextContent("You're offline");
  });

  it("announces errors immediately as an alert", () => {
    render(<Banner tone="error">Month is paid</Banner>);
    expect(screen.getByRole("alert")).toHaveTextContent("Month is paid");
  });
});

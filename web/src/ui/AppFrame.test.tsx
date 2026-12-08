import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vite-plus/test";
import { AppFrame } from "./AppFrame";

describe("AppFrame", () => {
  it("wraps the page in one column", () => {
    render(
      <AppFrame>
        <p>Page</p>
      </AppFrame>,
    );
    expect(screen.getByText("Page").parentElement).toHaveAttribute("data-app-frame");
  });
});

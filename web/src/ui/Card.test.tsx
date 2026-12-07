import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vite-plus/test";
import { Card } from "./Card";

describe("Card", () => {
  it("renders its content", () => {
    render(<Card>Milk 2 L</Card>);
    expect(screen.getByText("Milk 2 L")).toBeInTheDocument();
  });

  it("can be a labelled section", () => {
    render(
      <Card as="section" aria-label="Today">
        Milk
      </Card>,
    );
    expect(screen.getByRole("region", { name: "Today" })).toHaveTextContent("Milk");
  });
});

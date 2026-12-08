import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useState } from "react";
import { describe, expect, it, vi } from "vite-plus/test";
import { codeDigits } from "./codeDigits";
import { CodeInput } from "./CodeInput";

function Harness({ onComplete }: { onComplete?: (digits: string) => void }) {
  const [code, setCode] = useState("");
  return <CodeInput value={code} onChange={setCode} onComplete={onComplete} />;
}

const boxes = (container: HTMLElement) =>
  Array.from(container.querySelectorAll("[aria-hidden='true']"));

describe("codeDigits", () => {
  it("keeps up to four digits", () => {
    expect(codeDigits("12 34")).toBe("1234");
    expect(codeDigits("a1-2b3")).toBe("123");
    expect(codeDigits("123456")).toBe("1234");
    expect(codeDigits("")).toBe("");
  });
});

describe("CodeInput", () => {
  it("is one numeric, one-time-code input named for screen readers", () => {
    render(<Harness />);
    const input = screen.getByRole("textbox", { name: "4-digit code" });
    expect(input).toHaveAttribute("inputmode", "numeric");
    expect(input).toHaveAttribute("autocomplete", "one-time-code");
    expect(input).toHaveAccessibleDescription("0 of 4 digits entered");
  });

  it("drops non-digits, shows dots and says how many are in", async () => {
    const { container } = render(<Harness />);
    const input = screen.getByRole("textbox", { name: "4-digit code" });
    await userEvent.type(input, "1a2");

    expect(input).toHaveValue("12");
    expect(input).toHaveAccessibleDescription("2 of 4 digits entered");
    expect(boxes(container).map((box) => box.textContent)).toEqual(["•", "•", "", ""]);
  });

  it("marks the next box while focused", async () => {
    const { container } = render(<Harness />);
    await userEvent.type(screen.getByRole("textbox"), "1");
    const active = boxes(container).map((box) => box.hasAttribute("data-active"));
    expect(active).toEqual([false, true, false, false]);

    await userEvent.tab();
    expect(boxes(container).some((box) => box.hasAttribute("data-active"))).toBe(false);
  });

  it("takes a pasted code with spaces and completes once", async () => {
    const onComplete = vi.fn();
    render(<Harness onComplete={onComplete} />);
    const input = screen.getByRole("textbox");
    await userEvent.click(input);
    await userEvent.paste("12 34");

    expect(input).toHaveValue("1234");
    expect(onComplete).toHaveBeenCalledExactlyOnceWith("1234");

    // More typing at four digits changes nothing and doesn't complete again.
    await userEvent.type(input, "5");
    expect(input).toHaveValue("1234");
    expect(onComplete).toHaveBeenCalledTimes(1);
  });
});

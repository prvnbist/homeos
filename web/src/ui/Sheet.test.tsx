import { fireEvent, render, screen } from "@testing-library/react";
import { userEvent } from "@testing-library/user-event";
import { useState } from "react";
import { describe, expect, it, vi } from "vite-plus/test";
import { Sheet } from "./Sheet";

function Harness({ onClose = () => {} }: { onClose?: () => void }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button type="button" onClick={() => setOpen(true)}>
        Log milk
      </button>
      <Sheet
        open={open}
        title="Milk today"
        onClose={() => {
          onClose();
          setOpen(false);
        }}
      >
        <label>
          Quantity <input defaultValue="2" />
        </label>
      </Sheet>
    </>
  );
}

async function openSheet(onClose?: () => void) {
  render(<Harness onClose={onClose} />);
  await userEvent.click(screen.getByRole("button", { name: "Log milk" }));
  return screen.getByRole("dialog", { name: "Milk today" });
}

describe("Sheet", () => {
  it("opens as a dialog named by its title", async () => {
    const dialog = await openSheet();
    expect(dialog).toHaveAttribute("open");
    expect(dialog).toHaveTextContent("Quantity");
  });

  it("is closed and hidden until opened", () => {
    render(<Harness />);
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
  });

  it("closes on Escape (the dialog's cancel event)", async () => {
    const onClose = vi.fn();
    const dialog = await openSheet(onClose);
    const cancel = new Event("cancel", { cancelable: true });
    fireEvent(dialog, cancel);
    expect(cancel.defaultPrevented).toBe(true);
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("closes from its Close button", async () => {
    const onClose = vi.fn();
    await openSheet(onClose);
    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("closes on a backdrop tap but not on a tap inside", async () => {
    const onClose = vi.fn();
    const dialog = await openSheet(onClose);
    fireEvent.click(screen.getByText("Quantity"));
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.click(dialog);
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("closes on a downward swipe past the threshold, not a short one", async () => {
    const onClose = vi.fn();
    await openSheet(onClose);
    const handle = screen.getByTestId("sheet-handle");

    fireEvent.pointerDown(handle, { clientY: 100, pointerId: 1 });
    fireEvent.pointerMove(handle, { clientY: 130, pointerId: 1 });
    fireEvent.pointerUp(handle, { clientY: 130, pointerId: 1 });
    expect(onClose).not.toHaveBeenCalled();

    fireEvent.pointerDown(handle, { clientY: 100, pointerId: 1 });
    fireEvent.pointerMove(handle, { clientY: 220, pointerId: 1 });
    fireEvent.pointerUp(handle, { clientY: 220, pointerId: 1 });
    expect(onClose).toHaveBeenCalledOnce();
  });

  it("locks page scroll while open and returns focus to the trigger on close", async () => {
    await openSheet();
    expect(document.body.style.overflow).toBe("hidden");

    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(document.body.style.overflow).toBe("");
    expect(screen.getByRole("button", { name: "Log milk" })).toHaveFocus();
  });
});

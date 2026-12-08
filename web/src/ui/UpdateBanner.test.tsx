import { render, screen } from "@testing-library/react";
import { userEvent } from "@testing-library/user-event";
import { describe, expect, it, vi } from "vite-plus/test";
import { UpdateBanner } from "./UpdateBanner";

describe("UpdateBanner", () => {
  it("shows nothing until an update is waiting", () => {
    render(<UpdateBanner needRefresh={false} onReload={() => {}} />);
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });

  it("offers a reload when an update is waiting, and reloads only once", async () => {
    const onReload = vi.fn();
    render(<UpdateBanner needRefresh onReload={onReload} />);
    expect(screen.getByRole("status")).toHaveTextContent("A new version of HomeOS is ready");

    const reload = screen.getByRole("button", { name: "Reload" });
    await userEvent.click(reload);
    await userEvent.click(reload);
    expect(onReload).toHaveBeenCalledOnce();
    expect(reload).toBeDisabled();
  });
});

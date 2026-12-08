import {
  useId,
  useLayoutEffect,
  useRef,
  type MouseEvent,
  type PointerEvent,
  type ReactNode,
  type SyntheticEvent,
} from "react";
import styles from "./Sheet.module.css";

/** How far (px) the sheet must be dragged down before letting go closes it. */
const SWIPE_CLOSE_DISTANCE = 80;

type SheetProps = {
  open: boolean;
  title: string;
  /** Called for Escape, a backdrop tap, the Close button or a swipe down. The parent
   *  closes the sheet by setting `open` to false. */
  onClose: () => void;
  children: ReactNode;
};

/** A bottom sheet built on a modal `<dialog>`: the page behind is inert, focus stays
 *  inside, and focus returns to whatever opened it. */
export function Sheet({ open, ...props }: SheetProps) {
  return open ? <OpenSheet {...props} /> : null;
}

function OpenSheet({ title, onClose, children }: Omit<SheetProps, "open">) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const dragStart = useRef<number | null>(null);
  const titleId = useId();

  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    const opener = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const overflow = document.body.style.overflow;

    document.body.style.overflow = "hidden";
    dialog.showModal();

    return () => {
      dialog.close();
      document.body.style.overflow = overflow;
      opener?.focus();
    };
  }, []);

  function handleCancel(event: SyntheticEvent<HTMLDialogElement>) {
    // Keep the parent in charge of `open`, so Escape goes through onClose like the rest.
    event.preventDefault();
    onClose();
  }

  function handleClick(event: MouseEvent<HTMLDialogElement>) {
    // The panel's content fills the dialog, so a click on the dialog itself is the backdrop.
    if (event.target === event.currentTarget) onClose();
  }

  function setDrag(distance: number) {
    const dialog = dialogRef.current;
    if (dialog) dialog.style.transform = distance > 0 ? `translateY(${distance}px)` : "";
  }

  function handlePointerDown(event: PointerEvent<HTMLElement>) {
    dragStart.current = event.clientY;
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }

  function handlePointerMove(event: PointerEvent<HTMLElement>) {
    if (dragStart.current !== null) setDrag(event.clientY - dragStart.current);
  }

  function handlePointerUp(event: PointerEvent<HTMLElement>) {
    if (dragStart.current === null) return;
    const distance = event.clientY - dragStart.current;
    dragStart.current = null;
    setDrag(0);
    if (distance > SWIPE_CLOSE_DISTANCE) onClose();
  }

  return (
    <dialog
      ref={dialogRef}
      className={styles.sheet}
      aria-labelledby={titleId}
      onCancel={handleCancel}
      onClick={handleClick}
    >
      <div className={styles.panel}>
        <header
          className={styles.header}
          data-testid="sheet-handle"
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUp}
          onPointerCancel={handlePointerUp}
        >
          <span className={styles.grabber} aria-hidden="true" />
          <h2 id={titleId} className={styles.title}>
            {title}
          </h2>
          <button type="button" className={styles.close} aria-label="Close" onClick={onClose}>
            <span aria-hidden="true">×</span>
          </button>
        </header>
        <div className={styles.body}>{children}</div>
      </div>
    </dialog>
  );
}

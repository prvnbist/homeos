import type { ButtonHTMLAttributes } from "react";
import styles from "./Button.module.css";

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  /** primary: solid green · secondary: soft green · outline: white with a border · plain: text only */
  variant?: "primary" | "secondary" | "outline" | "plain";
  /** large: a screen's or sheet's main action (52 px) · pill: a small action in a row (36 px,
   *  with a 44 px tap area) */
  size?: "large" | "pill";
  /** Stretch to the width of its container. */
  fullWidth?: boolean;
};

/** Buttons as in "HomeOS — iPhone designs". Defaults to `type="button"` so it never submits
 *  a form unless asked to. */
export function Button({
  variant = "primary",
  size = "large",
  fullWidth = false,
  type = "button",
  className,
  ...rest
}: ButtonProps) {
  const classes = [styles.button, fullWidth && styles.full, className].filter(Boolean).join(" ");
  return (
    <button type={type} data-variant={variant} data-size={size} className={classes} {...rest} />
  );
}

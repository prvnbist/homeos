import type { HTMLAttributes, ReactNode } from "react";
import styles from "./Card.module.css";

type CardProps = HTMLAttributes<HTMLElement> & {
  /** `section` for a landmark with its own label; `div` otherwise. */
  as?: "div" | "section";
  children: ReactNode;
};

/** A white rounded block on the grey page, as on the iOS home screen. */
export function Card({ as: Tag = "div", className, children, ...rest }: CardProps) {
  return (
    <Tag className={className ? `${styles.card} ${className}` : styles.card} {...rest}>
      {children}
    </Tag>
  );
}

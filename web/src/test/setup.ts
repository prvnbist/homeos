import "@testing-library/jest-dom/vitest";
import { cleanup } from "@testing-library/react";
import { afterEach } from "vite-plus/test";

// jsdom has no scrolling; the router restores scroll position on navigation.
window.scrollTo = () => {};

// jsdom's <dialog> has no showModal/close. This stand-in only toggles `open` and fires
// `close`; the real modal behaviour (inert page, focus trap) is checked in a browser.
HTMLDialogElement.prototype.showModal = function (this: HTMLDialogElement) {
  this.setAttribute("open", "");
};
HTMLDialogElement.prototype.close = function (this: HTMLDialogElement) {
  if (!this.hasAttribute("open")) return;
  this.removeAttribute("open");
  this.dispatchEvent(new Event("close"));
};

afterEach(() => cleanup());

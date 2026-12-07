import "@testing-library/jest-dom/vitest";
import { cleanup } from "@testing-library/react";
import { afterEach } from "vite-plus/test";

// jsdom has no scrolling; the router restores scroll position on navigation.
window.scrollTo = () => {};

afterEach(() => cleanup());

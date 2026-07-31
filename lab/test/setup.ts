// Vitest setup. Deliberately thin: the bench's core has no DOM at all, and the
// component tests want as little global mocking as possible.
import "@testing-library/jest-dom/vitest";
import { cleanup } from "@testing-library/react";
import { afterEach } from "vitest";

// RTL only auto-registers cleanup when vitest runs with `globals: true`, which
// this project does not. Without it, one test's dialog portal is still in
// document.body when the next one queries it.
afterEach(cleanup);

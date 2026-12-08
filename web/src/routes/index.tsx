import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/")({
  component: Home,
});

/** Blank until the `home` module adds the Today strip and app grid. */
function Home() {
  return (
    <main>
      <h1>HomeOS</h1>
    </main>
  );
}

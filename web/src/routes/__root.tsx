import { createRootRoute, Link, Outlet } from "@tanstack/react-router";

export const Route = createRootRoute({
  component: Outlet,
  notFoundComponent: NotFound,
});

function NotFound() {
  return (
    <main>
      <h1>Page not found</h1>
      <Link to="/">Go to Home</Link>
    </main>
  );
}

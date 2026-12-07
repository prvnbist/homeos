import { createRootRoute, Link, Outlet } from "@tanstack/react-router";
import { AppFrame } from "../ui/AppFrame";

export const Route = createRootRoute({
  component: Root,
  notFoundComponent: NotFound,
});

function Root() {
  return (
    <AppFrame>
      <Outlet />
    </AppFrame>
  );
}

function NotFound() {
  return (
    <main>
      <h1>Page not found</h1>
      <Link to="/">Go to Home</Link>
    </main>
  );
}

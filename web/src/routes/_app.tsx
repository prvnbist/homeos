import { createFileRoute, redirect } from "@tanstack/react-router";

// Every route that needs a session sits under this layout. Signed out, it sends the visitor
// to Log in, remembering where they were going (left out for Home, the default anyway).
export const Route = createFileRoute("/_app")({
  beforeLoad: ({ context, location }) => {
    const { member } = context.session.getState();
    if (!member) {
      throw redirect({
        to: "/login",
        search: location.href === "/" ? {} : { redirect: location.href },
      });
    }
    return { member };
  },
});

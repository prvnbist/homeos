import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useMember, useSession } from "../../auth/useSession";
import { Button } from "../../ui/Button";
import styles from "./index.module.css";

export const Route = createFileRoute("/_app/")({
  component: Home,
});

/** Blank until the `home` module adds the Today strip and app grid. Until `home` brings
 *  Settings, the signed-in line and Log out live here (SPEC-web-auth decision 1). */
function Home() {
  const member = useMember();
  const session = useSession();
  const navigate = useNavigate();

  async function logOut() {
    await session.logout();
    await navigate({ to: "/login" });
  }

  return (
    <main className={styles.home}>
      <h1>HomeOS</h1>
      {member && <p className={styles.signedIn}>Signed in as {member.displayName}</p>}
      <Button variant="outline" fullWidth onClick={() => void logOut()}>
        Log out
      </Button>
    </main>
  );
}

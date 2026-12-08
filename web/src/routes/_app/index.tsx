import { createFileRoute, useNavigate } from "@tanstack/react-router";
import { useMember, useSession } from "../../auth/useSession";
import { dataErrorMessage } from "../../data/dataError";
import { memberName, useHousehold } from "../../data/household";
import { queryError, useRefreshErrorBanner } from "../../data/queryErrors";
import { Button } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { PullToRefresh } from "../../ui/PullToRefresh";
import styles from "./index.module.css";

export const Route = createFileRoute("/_app/")({
  component: Home,
});

/** A stand-in until the `home` module adds the Today strip and app grid: the household and
 *  its members, to show data end to end. Until `home` brings Settings, the signed-in line
 *  and Log out live here (SPEC-web-auth decision 1). */
function Home() {
  const member = useMember();
  const session = useSession();
  const navigate = useNavigate();
  const household = useHousehold();
  useRefreshErrorBanner(household);

  async function logOut() {
    await session.logout();
    await navigate({ to: "/login" });
  }

  return (
    <PullToRefresh onRefresh={() => household.refetch()}>
      <main className={styles.home}>
        <h1>HomeOS</h1>
        {member && <p className={styles.signedIn}>Signed in as {member.displayName}</p>}
        <HouseholdCard query={household} me={member?.id ?? ""} />
        <Button variant="outline" fullWidth onClick={() => void logOut()}>
          Log out
        </Button>
      </main>
    </PullToRefresh>
  );
}

function HouseholdCard({ query, me }: { query: ReturnType<typeof useHousehold>; me: string }) {
  const { data } = query;

  if (data) {
    return (
      <Card as="section" aria-labelledby="household-name">
        <h2 id="household-name" className={styles.name}>
          {data.household.name}
        </h2>
        <h3 className={styles.label}>Members</h3>
        <ul className={styles.members}>
          {data.members.map((member) => (
            <li key={member.id}>{memberName(data, me, member.id)}</li>
          ))}
        </ul>
      </Card>
    );
  }

  const error = queryError(query.error);
  if (error) {
    return (
      <Card as="section" aria-label="Household" className={styles.failed}>
        <p className={styles.message}>{dataErrorMessage(error)}</p>
        <Button variant="outline" onClick={() => void query.refetch()}>
          Retry
        </Button>
      </Card>
    );
  }

  if (query.fetchStatus === "paused") {
    return (
      <Card as="section" aria-label="Household">
        <p className={styles.message}>Your household will load when you’re back online.</p>
      </Card>
    );
  }

  return (
    <Card as="section" aria-label="Household" aria-busy="true">
      <span className={styles.placeholder} data-size="title" />
      <span className={styles.placeholder} />
      <span className={styles.placeholder} />
      <span className={styles.visuallyHidden}>Loading your household</span>
    </Card>
  );
}

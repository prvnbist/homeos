// The household's name and its members. Port of HouseholdRepository.swift.
import { useQuery } from "@tanstack/react-query";
import type { DataService } from "./dataService";
import { DataFailure } from "./dataError";
import type { HouseholdRecord, MemberRecord } from "./models";
import { HOUSEHOLD, MEMBER } from "./tables";
import { useDataService } from "./useData";

export interface HouseholdSnapshot {
  readonly household: HouseholdRecord;
  /** By display name. */
  readonly members: readonly MemberRecord[];
}

export const householdKey = (householdId: string) => ["household", householdId] as const;

export async function loadHousehold(service: DataService): Promise<HouseholdSnapshot> {
  const [households, members] = await Promise.all([
    service.rows(HOUSEHOLD),
    service.rows(MEMBER, { orderBy: "display_name" }),
  ]);
  const household = households[0];
  if (!household) throw new DataFailure({ kind: "server", detail: "household: no row" });
  return { household, members };
}

export function useHousehold() {
  const service = useDataService();
  return useQuery({
    queryKey: householdKey(service.member.householdId),
    queryFn: () => loadHousehold(service),
  });
}

/** The display name for a member id: "You" for the signed-in member, null if unknown. */
export function memberName(
  snapshot: HouseholdSnapshot | undefined,
  me: string,
  memberId: string | null,
): string | null {
  if (memberId === null) return null;
  if (memberId === me) return "You";
  return snapshot?.members.find((member) => member.id === memberId)?.displayName ?? null;
}

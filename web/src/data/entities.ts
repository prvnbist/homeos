// The household's deliveries, help and subscriptions with their schedule and rate
// histories. Port of the reads in EntityRepository.swift.
import { useQuery } from "@tanstack/react-query";
import type { LocalDate } from "../core/localDate";
import type { BillInput } from "../core/models";
import type { DataService } from "./dataService";
import type { EntityKind, EntityRecord } from "./models";
import {
  entryCore,
  rateVersion,
  scheduleVersion,
  type EntryRecord,
  type RateRecord,
  type ScheduleRecord,
} from "./records";
import { ENTITY, RATE, SCHEDULE } from "./tables";
import { useDataService } from "./useData";

export interface EntitiesSnapshot {
  /** By name. */
  readonly entities: readonly EntityRecord[];
  /** By start date. */
  readonly schedules: readonly ScheduleRecord[];
  /** By start date. */
  readonly rates: readonly RateRecord[];
}

export const entitiesKey = (householdId: string) => ["entities", householdId] as const;

export async function loadEntities(service: DataService): Promise<EntitiesSnapshot> {
  const [entities, schedules, rates] = await Promise.all([
    service.rows(ENTITY, { orderBy: "name" }),
    service.rows(SCHEDULE, { orderBy: "effective_from" }),
    service.rows(RATE, { orderBy: "effective_from" }),
  ]);
  return { entities, schedules, rates };
}

export function useEntities() {
  const service = useDataService();
  return useQuery({
    queryKey: entitiesKey(service.member.householdId),
    queryFn: () => loadEntities(service),
  });
}

export function entitiesOf(snapshot: EntitiesSnapshot, kind: EntityKind): EntityRecord[] {
  return snapshot.entities.filter((entity) => entity.type === kind);
}

/** The latest version starting on or before `date`. */
function inEffect<Row extends { entityId: string; effectiveFrom: LocalDate }>(
  rows: readonly Row[],
  entityId: string,
  date: LocalDate,
): Row | null {
  let found: Row | null = null;
  for (const row of rows) {
    if (row.entityId !== entityId || date.isBefore(row.effectiveFrom)) continue;
    if (!found || found.effectiveFrom.isBefore(row.effectiveFrom)) found = row;
  }
  return found;
}

/** The schedule in effect on `date`, as stored. */
export function scheduleOn(snapshot: EntitiesSnapshot, entityId: string, date: LocalDate) {
  return inEffect(snapshot.schedules, entityId, date);
}

/** The rate in effect on `date`. */
export function rateOn(snapshot: EntitiesSnapshot, entityId: string, date: LocalDate) {
  return inEffect(snapshot.rates, entityId, date);
}

/** Everything bill maths needs for one entity; `entries` may hold other entities' too. */
export function billInput(
  snapshot: EntitiesSnapshot,
  entity: EntityRecord,
  entries: readonly EntryRecord[] = [],
): BillInput {
  return {
    billing: entity.billing,
    unitScale: entity.unitScale,
    prorate: entity.prorate,
    endsOn: entity.endsOn,
    rates: snapshot.rates.filter((rate) => rate.entityId === entity.id).map(rateVersion),
    schedules: snapshot.schedules
      .filter((schedule) => schedule.entityId === entity.id)
      .map(scheduleVersion)
      .filter((version) => version !== null),
    entries: entries.filter((entry) => entry.entityId === entity.id).map(entryCore),
  };
}

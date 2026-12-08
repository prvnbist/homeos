// The household's deliveries, help and subscriptions with their schedule and rate
// histories. Port of the reads in EntityRepository.swift.
import { useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { useMemo } from "react";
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
import { writing } from "./writing";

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

// MARK: Writes

/** The entity writes, each refreshing `entities` afterwards whether or not it succeeded. */
export function entityWrites(service: DataService, queryClient: QueryClient) {
  const keys = [entitiesKey(service.member.householdId)];
  return {
    /**
     * Saves an entity with any new schedule or rate version, in iOS's order: the schedules
     * of a subscription being resumed first (so its `ends_on` is never cleared without
     * them), then the entity (the versions reference it), then the schedule, then the
     * rate. Stops at the first refusal.
     */
    saveEntity: (change: {
      entity: EntityRecord;
      schedule?: ScheduleRecord | null;
      rate?: RateRecord | null;
      resumeSchedules?: readonly ScheduleRecord[];
    }) =>
      writing(queryClient, keys, async () => {
        for (const version of change.resumeSchedules ?? []) await service.save(SCHEDULE, version);
        await service.save(ENTITY, change.entity);
        if (change.schedule) await service.save(SCHEDULE, change.schedule);
        if (change.rate) await service.save(RATE, change.rate);
      }),

    /** Adds or corrects a rate version; the server reprices open months from its start. */
    saveRate: (rate: RateRecord) =>
      writing(queryClient, keys, async () => {
        await service.save(RATE, rate);
      }),

    deleteRate: (rate: RateRecord) =>
      writing(queryClient, keys, async () => {
        await service.softDelete(RATE, rate);
      }),

    deleteEntity: (entity: EntityRecord) =>
      writing(queryClient, keys, async () => {
        await service.softDelete(ENTITY, entity);
      }),
  };
}

export function useEntityWrites() {
  const service = useDataService();
  const queryClient = useQueryClient();
  return useMemo(() => entityWrites(service, queryClient), [service, queryClient]);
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

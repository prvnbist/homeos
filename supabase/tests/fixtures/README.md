# Shared money fixtures

One set of test cases that both money implementations must pass to the paisa:

- Swift: `ios/Packages/HomeOSCore` (`swift test`)
- SQL: `supabase/migrations/*_billing_*.sql` (pgTAP, `supabase test db --remote`)

The files live in `supabase/tests/fixtures/` because `supabase test db` mounts only
`supabase/tests/` into its container. `shared/fixtures` is a symlink to this folder,
and the Swift tests read through it.

When billing behaviour changes, change these files first, then both implementations.
Every expected value carries a `working` note explaining how it was worked out by hand.

## Files

| File | Each case | Checked by |
| --- | --- | --- |
| `money.json` | `amount`: `qty`, `rate_paise`, `unit_scale` → `amount_paise`. `prorate`: `rate_paise`, `days`, `cycle_days` → `amount_paise` | `Money.amount`, `Money.prorate` · `amount_paise()`, `prorate_paise()` |
| `fixed_ids.json` | `namespace`; `cases`: `name` → `uuid` (UUID v5); `builders`: the named IDs for one entity | `FixedID` · `fixed_id()` |
| `rrule.json` | `valid`: `rrule`, optional `from`/`until`, `expect[]`: `month` → `dates`. `invalid`: `rrule` that must be rejected | `RRule` · `rrule_valid()`, `rrule_dates()` |
| `bills.json` | `scenarios[]`: `entity`, `rates`, `schedules`, `entries`, `expect[]`: `month` → `amount_paise` | `BillCalculator` · `month_bill()` |

## Conventions

- Money is integer paise, quantities are in the smallest unit (ml, g, count).
- Dates are `yyyy-mm-dd`; a `month` is the 1st of the month.
- Rounding is `(2·qty·rate + scale) / (2·scale)` in integer maths (half up).
- An rrule is two lines joined by `\n`: `DTSTART:yyyymmdd` then `RRULE:…`, using only
  `FREQ` (DAILY, WEEKLY, MONTHLY, YEARLY), `INTERVAL` (1–99), `BYDAY` (DAILY and WEEKLY,
  plain weekdays) and `BYMONTHDAY` (MONTHLY, 1–31 or −31 to −1). DTSTART is the anchor;
  a schedule version's `effective_from` only limits which dates count. A month day past
  the end of a month falls on its last day.
- In `bills.json`, omitted fields take the column defaults: `prorate` false, `status`
  `active`, `ends_on` none, `deleted` false, `rate_overridden` false, `slot` none.
  `added_after_entries` marks a backdated rate that SQL inserts after the entries, so
  the server's repricing is checked against pricing from the full history.

// The shared fixtures in shared/fixtures/ that Swift and SQL are also tested against.
// They are imported in place (shared/fixtures is a symlink), never copied into web/.
import { describe, expect, it } from "vite-plus/test";
import money from "../../../shared/fixtures/money.json";
import { amount, prorate } from "./money";

describe("money.json", () => {
  describe("amount", () => {
    it.each(money.amount)(
      "$qty × $rate_paise ÷ $unit_scale = $amount_paise",
      ({ qty, rate_paise, unit_scale, amount_paise }) => {
        expect(amount(qty, rate_paise, unit_scale)).toBe(amount_paise);
      },
    );
  });

  describe("prorate", () => {
    it.each(money.prorate)(
      "$rate_paise × $days ÷ $cycle_days = $amount_paise",
      ({ rate_paise, days, cycle_days, amount_paise }) => {
        expect(prorate(rate_paise, days, cycle_days)).toBe(amount_paise);
      },
    );
  });
});

import Decimal from "decimal.js";
export const D = Decimal.clone({
  precision: 60,
  rounding: Decimal.ROUND_HALF_UP,
});
export function decimal(value: unknown) {
  if (typeof value !== "string" && typeof value !== "number") return new D(0);
  return new D(value || 0);
}
export function money(value: unknown) {
  return decimal(value).toDecimalPlaces(2).toFixed(2);
}
export function displayMoney(value: unknown, locale = "uz") {
  if (value === null || value === undefined || value === "") return "—";
  try {
    return displayNumber(money(value), locale);
  } catch {
    return "—";
  }
}
export function displayNumber(value: unknown, locale = "uz") {
  if (value === null || value === undefined || value === "") return "—";
  try {
    const n = decimal(value),
      [whole, fraction] = n.toFixed().split(".");
    const integer = BigInt(whole);
    return (
      (n.isNegative() && integer === 0n ? "-" : "") +
      integer.toLocaleString(locale === "uz" ? "uz-UZ" : "ru-RU") +
      (fraction ? "," + fraction : "")
    );
  } catch {
    return "—";
  }
}
export function saleTotals(
  lines: { quantity: string; price: string; discount_amount?: string }[],
  discount = "0",
  payments: { amount: string }[] = [],
) {
  const gross = lines.reduce(
    (sum, line) =>
      sum.plus(
        decimal(line.quantity)
          .times(line.price)
          .toDecimalPlaces(2)
          .minus(line.discount_amount || 0),
      ),
    new D(0),
  );
  const total = gross.minus(discount || 0),
    paid = payments.reduce((sum, p) => sum.plus(p.amount || 0), new D(0));
  return {
    total_amount: money(total.toString()),
    paid_amount: money(paid.toString()),
    debt_amount: money(total.minus(paid).toString()),
  };
}

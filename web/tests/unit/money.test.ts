import { test } from "node:test";
import assert from "node:assert/strict";
import {
  displayMoney,
  displayNumber,
  money,
  saleTotals,
} from "../../src/lib/money";
test("money never loses integer precision and rounds halfway upward", () => {
  assert.equal(money("9999999999999999.99"), "9999999999999999.99");
  assert.equal(money("1.005"), "1.01");
  assert.equal(
    displayMoney("9007199254740993.12", "ru").replace(/[\s\u00a0]/g, ""),
    "9007199254740993,12",
  );
});
test("sale preview rounds each line before discounts and split payments", () => {
  assert.deepEqual(
    saleTotals(
      [
        { quantity: "0.333333", price: "10", discount_amount: "0.01" },
        { quantity: "2", price: "100000000000000.03", discount_amount: "0" },
      ],
      "1.01",
      [{ amount: "100" }, { amount: "50" }],
    ),
    {
      total_amount: "200000000000002.37",
      paid_amount: "150.00",
      debt_amount: "199999999999852.37",
    },
  );
});

test("small inventory quantities and negative cents remain visible", () => {
  assert.equal(displayNumber("0.000001"), "0,000001");
  assert.equal(displayMoney("-0.01"), "-0,01");
  assert.equal(displayMoney(undefined), "—");
});

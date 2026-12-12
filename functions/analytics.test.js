"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const {previousRange, summarizeOrders, validatedRange} = require("./analytics");

const DAY = 24 * 60 * 60 * 1000;
// 1 Dec 2026 00:00 in Pakistan (UTC+5).
const from = Date.UTC(2026, 11, 1) - 5 * 60 * 60 * 1000;
const range = {from, to: from + 3 * DAY, offset: 300};
const at = (dayIndex, hour) => ({toMillis: () => from + dayIndex * DAY + hour * 3600000});

const orders = [
  {createdAt: at(0, 13), status: "delivered", totalCents: 2000, discountCents: 200,
    couponCode: "HUNGRY10", fulfillmentMethod: "delivery", paymentMethod: "card_payment",
    items: [{menuItemId: "cheese-pizza", name: "Classic Cheese Pizza", quantity: 1,
      totalPriceCents: 1500}]},
  {createdAt: at(0, 13), status: "placed", totalCents: 1000,
    fulfillmentMethod: "pickup", paymentMethod: "card_payment",
    items: [{menuItemId: "fries", name: "Signature Fries", quantity: 3, totalPriceCents: 900}]},
  {createdAt: at(2, 20), status: "collected", total: 5, discount: 0,
    fulfillmentMethod: "pickup", paymentMethod: "cash_on_delivery",
    items: [{menuItemId: "fries", name: "Signature Fries", quantity: 1, totalPrice: 2.99}]},
  {createdAt: at(1, 9), status: "cancelled", totalCents: 9999,
    fulfillmentMethod: "delivery", paymentMethod: "cash_on_delivery", items: []},
  {createdAt: at(5, 9), status: "delivered", totalCents: 7777, items: []},
];

test("summarises revenue, splits, days, hours, items and coupons", () => {
  const summary = summarizeOrders(orders, range);
  assert.equal(summary.orders, 3);
  assert.equal(summary.revenueCents, 3500);
  assert.equal(summary.averageOrderCents, 1167);
  assert.equal(summary.cancelledOrders, 1);
  assert.equal(summary.cancellationRate, 0.25);
  assert.deepEqual(summary.pickup, {orders: 2, revenueCents: 1500});
  assert.deepEqual(summary.card, {orders: 2, revenueCents: 3000});
  assert.deepEqual(summary.byDay.map((d) => d.day), ["2026-12-01", "2026-12-02", "2026-12-03"]);
  assert.deepEqual(summary.byDay.map((d) => d.revenueCents), [3000, 0, 500]);
  assert.equal(summary.byHour[13].orders, 2);
  assert.equal(summary.byHour[13].revenueCents, 3000);
  assert.equal(summary.byHour[20].orders, 1);
  assert.equal(summary.topItems[0].name, "Classic Cheese Pizza");
  assert.equal(summary.topItems[1].quantity, 4);
  assert.equal(summary.topItems[1].revenueCents, 1199);
  assert.deepEqual(summary.coupons, [{code: "HUNGRY10", orders: 1, discountCents: 200}]);
});

test("compares with the period of the same length just before", () => {
  // Today until 6pm is compared with yesterday until 6pm.
  const today = {from: 10 * DAY, to: 10 * DAY + 18 * 3600000, offset: 300};
  assert.deepEqual(previousRange(today),
    {from: 9 * DAY, to: 9 * DAY + 18 * 3600000, offset: 300});
  // Six full days plus part of today is compared as seven days.
  const week = {from: 10 * DAY, to: 16.5 * DAY, offset: 0};
  assert.deepEqual(previousRange(week), {from: 3 * DAY, to: 9.5 * DAY, offset: 0});
});

test("rejects bad or oversized ranges", () => {
  const bad = (data) => assert.throws(() => validatedRange(data),
    (error) => error.code === "invalid-argument");
  bad({fromMs: 10, toMs: 5});
  bad({fromMs: 0, toMs: 200 * DAY});
  bad({fromMs: 0, toMs: DAY, timezoneOffsetMinutes: 2000});
  assert.deepEqual(validatedRange({fromMs: 0, toMs: DAY, timezoneOffsetMinutes: 300}),
    {from: 0, to: DAY, offset: 300});
});

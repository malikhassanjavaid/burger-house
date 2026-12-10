"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const {
  assertTransition,
  nextStatus,
  statusUpdate,
} = require("./order_status");

const ts = () => "server-time";
const failedPrecondition = (error) => error.code === "failed-precondition";

test("delivery orders move placed → preparing → out for delivery → delivered", () => {
  let order = {fulfillmentMethod: "delivery", status: "placed"};
  const seen = [];
  while (nextStatus(order)) {
    const next = nextStatus(order);
    assertTransition(order, next);
    seen.push(next);
    order = {...order, status: next};
  }
  assert.deepEqual(seen, ["preparing", "out_for_delivery", "delivered"]);
});

test("pickup orders end with ready for pickup → collected", () => {
  let order = {fulfillmentMethod: "pickup", status: "placed"};
  const seen = [];
  while (nextStatus(order)) {
    seen.push(nextStatus(order));
    order = {...order, status: nextStatus(order)};
  }
  assert.deepEqual(seen, ["preparing", "ready_for_pickup", "collected"]);
});

test("steps cannot be skipped, repeated or mixed between delivery and pickup", () => {
  const placed = {fulfillmentMethod: "delivery", status: "placed"};
  assert.throws(() => assertTransition(placed, "delivered"), failedPrecondition);
  assert.throws(() => assertTransition(placed, "placed"), failedPrecondition);
  assert.throws(() => assertTransition(
    {fulfillmentMethod: "delivery", status: "preparing"},
    "ready_for_pickup",
  ), failedPrecondition);
});

test("open orders can be cancelled; finished ones cannot change", () => {
  assertTransition({fulfillmentMethod: "pickup", status: "preparing"}, "cancelled");
  for (const status of ["delivered", "collected", "cancelled"]) {
    assert.throws(
      () => assertTransition({fulfillmentMethod: "delivery", status}, "cancelled"),
      failedPrecondition,
    );
  }
});

test("cash is marked paid on hand-over and status history is recorded", () => {
  const update = statusUpdate(
    {status: "out_for_delivery", paymentStatus: "pending"},
    "delivered",
    {serverTimestamp: ts},
  );
  assert.equal(update.status, "delivered");
  assert.equal(update.paymentStatus, "paid");
  assert.equal(update["statusHistory.delivered"], "server-time");
});

test("cancelling records a refund for card orders and cancels unpaid cash", () => {
  assert.equal(statusUpdate(
    {status: "placed", paymentStatus: "paid"},
    "cancelled",
    {serverTimestamp: ts, refunded: true},
  ).paymentStatus, "refunded");
  assert.equal(statusUpdate(
    {status: "placed", paymentStatus: "pending"},
    "cancelled",
    {serverTimestamp: ts},
  ).paymentStatus, "cancelled");
});

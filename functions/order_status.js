"use strict";

/**
 * Order status rules for the kitchen dashboard.
 *
 * Orders move forward one step at a time; the steps differ for delivery and
 * pickup. Any order that is not finished can be cancelled.
 */

const {HttpsError} = require("firebase-functions/v2/https");

const NEXT_STATUS = Object.freeze({
  delivery: Object.freeze({
    placed: "preparing",
    preparing: "out_for_delivery",
    out_for_delivery: "delivered",
  }),
  pickup: Object.freeze({
    placed: "preparing",
    preparing: "ready_for_pickup",
    ready_for_pickup: "collected",
  }),
});

const FINAL_STATUSES = new Set(["delivered", "collected", "cancelled"]);

function isFinalStatus(status) {
  return FINAL_STATUSES.has(status);
}

/** The status an order moves to next, or null when it is finished. */
function nextStatus(order) {
  const steps = NEXT_STATUS[order.fulfillmentMethod] || NEXT_STATUS.delivery;
  return steps[order.status || "placed"] || null;
}

/**
 * Throws unless `requested` is a legal change for `order`: the next step, or
 * "cancelled" while the order is still open.
 */
function assertTransition(order, requested) {
  const current = order.status || "placed";
  if (isFinalStatus(current)) {
    throw new HttpsError(
      "failed-precondition",
      `This order is already ${current.replace(/_/g, " ")}.`,
    );
  }
  if (requested === "cancelled") return;
  const expected = nextStatus(order);
  if (requested !== expected) {
    throw new HttpsError(
      "failed-precondition",
      "This order has moved on. Refresh and try again.",
    );
  }
}

/** The order fields to write when an order moves to `status`. */
function statusUpdate(order, status, {serverTimestamp, refunded = false}) {
  const update = {
    status,
    statusUpdatedAt: serverTimestamp(),
    [`statusHistory.${status}`]: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
  // Cash is collected at the door or counter when the order is handed over.
  if ((status === "delivered" || status === "collected") &&
      order.paymentStatus === "pending") {
    update.paymentStatus = "paid";
  }
  if (status === "cancelled") {
    update.paymentStatus = refunded ? "refunded" : (
      order.paymentStatus === "paid" ? order.paymentStatus : "cancelled"
    );
  }
  return update;
}

module.exports = {
  assertTransition,
  isFinalStatus,
  nextStatus,
  statusUpdate,
};

"use strict";

/**
 * Sales analytics for the manager dashboard, computed on the server from
 * stored order documents. All money is integer cents.
 */

const {HttpsError} = require("firebase-functions/v2/https");

const DAY_MS = 24 * 60 * 60 * 1000;
const MAX_RANGE_DAYS = 92;

/** Validates the requested range; `to` is exclusive. */
function validatedRange(data) {
  const from = Number(data && data.fromMs);
  const to = Number(data && data.toMs);
  const offset = Number((data && data.timezoneOffsetMinutes) || 0);
  if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) {
    throw new HttpsError("invalid-argument", "The date range is invalid.");
  }
  if (to - from > MAX_RANGE_DAYS * DAY_MS) {
    throw new HttpsError("invalid-argument", "Choose a range of 3 months or less.");
  }
  if (!Number.isInteger(offset) || Math.abs(offset) > 14 * 60) {
    throw new HttpsError("invalid-argument", "The time zone is invalid.");
  }
  return {from, to, offset};
}

function cents(order, key) {
  const value = order[`${key}Cents`];
  if (Number.isInteger(value)) return value;
  return Math.round(Number(order[key] || 0) * 100);
}

function toMillis(value) {
  if (!value) return null;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (value instanceof Date) return value.getTime();
  if (typeof value === "number") return value;
  return null;
}

/** The equally long period just before `range`, aligned to whole days. */
function previousRange({from, to, offset}) {
  const shift = Math.ceil((to - from) / DAY_MS) * DAY_MS;
  return {from: from - shift, to: to - shift, offset};
}

/** "YYYY-MM-DD" in the manager's local time. */
function localDay(ms, offset) {
  return new Date(ms + offset * 60000).toISOString().slice(0, 10);
}

function localHour(ms, offset) {
  return new Date(ms + offset * 60000).getUTCHours();
}

/**
 * Summarises orders created in [from, to).
 *
 * Revenue counts every order that was not cancelled; cancelled orders are
 * reported separately.
 */
function summarizeOrders(orders, {from, to, offset}) {
  const days = [];
  for (let day = localDay(from, offset); ;) {
    days.push(day);
    const next = new Date(Date.parse(`${day}T00:00:00Z`) + DAY_MS)
      .toISOString().slice(0, 10);
    if (Date.parse(`${next}T00:00:00Z`) - offset * 60000 >= to) break;
    day = next;
  }
  const byDay = new Map(days.map((day) => [day, {day, revenueCents: 0, orders: 0}]));
  const byHour = Array.from({length: 24}, (_, hour) => ({hour, orders: 0, revenueCents: 0}));
  const items = new Map();
  const coupons = new Map();

  const summary = {
    revenueCents: 0,
    orders: 0,
    cancelledOrders: 0,
    discountCents: 0,
    delivery: {orders: 0, revenueCents: 0},
    pickup: {orders: 0, revenueCents: 0},
    card: {orders: 0, revenueCents: 0},
    cash: {orders: 0, revenueCents: 0},
    statusCounts: {},
  };

  for (const order of orders) {
    const createdMs = toMillis(order.createdAt);
    if (createdMs === null || createdMs < from || createdMs >= to) continue;
    const status = order.status || "placed";
    summary.statusCounts[status] = (summary.statusCounts[status] || 0) + 1;
    if (status === "cancelled") {
      summary.cancelledOrders += 1;
      continue;
    }

    const total = cents(order, "total");
    summary.orders += 1;
    summary.revenueCents += total;
    summary.discountCents += cents(order, "discount");

    const fulfillment = order.fulfillmentMethod === "pickup" ? "pickup" : "delivery";
    summary[fulfillment].orders += 1;
    summary[fulfillment].revenueCents += total;
    const payment = order.paymentMethod === "card_payment" ? "card" : "cash";
    summary[payment].orders += 1;
    summary[payment].revenueCents += total;

    const day = byDay.get(localDay(createdMs, offset));
    if (day) {
      day.orders += 1;
      day.revenueCents += total;
    }
    const hour = byHour[localHour(createdMs, offset)];
    hour.orders += 1;
    hour.revenueCents += total;

    for (const line of order.items || []) {
      const key = line.menuItemId || line.name;
      const entry = items.get(key) || {
        menuItemId: line.menuItemId || null,
        name: line.name || "Item",
        quantity: 0,
        revenueCents: 0,
      };
      entry.quantity += Number(line.quantity) || 0;
      entry.revenueCents += Number.isInteger(line.totalPriceCents) ?
        line.totalPriceCents :
        Math.round(Number(line.totalPrice || 0) * 100);
      items.set(key, entry);
    }

    if (order.couponCode) {
      const coupon = coupons.get(order.couponCode) ||
        {code: order.couponCode, orders: 0, discountCents: 0};
      coupon.orders += 1;
      coupon.discountCents += cents(order, "discount");
      coupons.set(order.couponCode, coupon);
    }
  }

  const placedOrders = summary.orders + summary.cancelledOrders;
  return {
    ...summary,
    averageOrderCents: summary.orders ? Math.round(summary.revenueCents / summary.orders) : 0,
    cancellationRate: placedOrders ? summary.cancelledOrders / placedOrders : 0,
    byDay: [...byDay.values()],
    byHour,
    topItems: [...items.values()]
      .sort((a, b) => b.revenueCents - a.revenueCents || b.quantity - a.quantity)
      .slice(0, 8),
    coupons: [...coupons.values()].sort((a, b) => b.orders - a.orders),
  };
}

module.exports = {previousRange, summarizeOrders, validatedRange};

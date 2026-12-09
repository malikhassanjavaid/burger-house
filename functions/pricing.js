"use strict";

/**
 * Server-side pricing for Hungry Spot orders.
 *
 * The app only tells the server *what* the customer wants (menu item ids,
 * size, add-ons, quantity, coupon). Every amount is calculated here from
 * menu_catalog.json in integer cents, so a modified app cannot change what a
 * customer is charged.
 */

const {HttpsError} = require("firebase-functions/v2/https");
const catalog = require("./menu_catalog.json");

const MAX_CART_LINES = 40;
const MAX_QUANTITY = 50;
const MAX_ADD_ONS = 12;
const MAX_TEXT = 300;

const itemsById = new Map(catalog.items.map((item) => [item.id, item]));
const pattyChoiceIds = new Set(catalog.pattyChoiceBurgerIds);

function invalid(message) {
  return new HttpsError("invalid-argument", message);
}

function sizesFor(item) {
  if (item.category === "Burgers") {
    return pattyChoiceIds.has(item.id) ?
      catalog.sizes.BurgersPattyChoice :
      catalog.sizes.Burgers;
  }
  return catalog.sizes[item.category] || catalog.sizes.default;
}

function has(table, key) {
  return Object.prototype.hasOwnProperty.call(table, key);
}

function cleanText(value, field, {required = false, max = MAX_TEXT} = {}) {
  if (value === undefined || value === null) value = "";
  if (typeof value !== "string") throw invalid(`The ${field} is invalid.`);
  const text = value.trim();
  if (required && text.length === 0) throw invalid(`The ${field} is required.`);
  if (text.length > max) throw invalid(`The ${field} is too long.`);
  return text;
}

/** Returns the add-on price in cents, rejecting anything not on the menu. */
function addOnsPriceCents(item, addOns) {
  if (!Array.isArray(addOns) || addOns.length > MAX_ADD_ONS) {
    throw invalid(`The options for ${item.name} are invalid.`);
  }
  const seen = new Set();
  let crusts = 0;
  let total = 0;

  for (const raw of addOns) {
    if (typeof raw !== "string" || raw.length === 0 || raw.length > 80) {
      throw invalid(`The options for ${item.name} are invalid.`);
    }
    if (seen.has(raw)) {
      throw invalid(`The options for ${item.name} are invalid.`);
    }
    seen.add(raw);

    if (item.category === "Deals") {
      // Deal contents are descriptive choices (e.g. "Drink: Coke") and never
      // change the deal price.
      continue;
    }

    if (item.category === "Pizzas" && raw.endsWith(" crust")) {
      const crust = raw.slice(0, -" crust".length);
      if (!has(catalog.pizzaCrusts, crust) || ++crusts > 1) {
        throw invalid(`The crust for ${item.name} is invalid.`);
      }
      total += catalog.pizzaCrusts[crust];
      continue;
    }

    const toppings = catalog.toppings[item.category];
    if (!toppings || !has(toppings, raw)) {
      throw invalid(`"${raw}" is not available for ${item.name}.`);
    }
    total += toppings[raw];
  }
  return total;
}

/**
 * Prices one cart line. `line` comes straight from the client and is fully
 * validated; any client-supplied price fields are ignored.
 */
function priceLine(line) {
  if (!line || typeof line !== "object") throw invalid("A cart item is invalid.");
  const item = itemsById.get(line.menuItemId);
  if (!item) throw invalid("An item in your cart is no longer on the menu.");

  const quantity = line.quantity;
  if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_QUANTITY) {
    throw invalid(`The quantity for ${item.name} is invalid.`);
  }

  const sizes = sizesFor(item);
  let size = line.size === undefined || line.size === null ?
    Object.keys(sizes)[0] :
    line.size;
  // Older carts stored featured deals with the "Bundle" size label.
  if (item.category === "Deals" && size === "Bundle") size = "Meal Deal";
  if (typeof size !== "string" || !has(sizes, size)) {
    throw invalid(`The size for ${item.name} is invalid.`);
  }

  const addOns = line.addOns === undefined ? [] : line.addOns;
  const unitPriceCents = item.priceCents + sizes[size] +
    addOnsPriceCents(item, addOns);

  return {
    menuItemId: item.id,
    name: item.name,
    quantity,
    size,
    addOns: [...addOns],
    instructions: cleanText(line.instructions, "item instructions"),
    unitPriceCents,
    totalPriceCents: unitPriceCents * quantity,
  };
}

function normalizeCoupon(code) {
  if (code === undefined || code === null || code === "") return null;
  if (typeof code !== "string" || code.length > 40) {
    throw invalid("The coupon code is invalid.");
  }
  return code.trim().toUpperCase() || null;
}

/**
 * Prices a whole cart.
 *
 * @param {object} cart {items, fulfillmentMethod, couponCode}
 * @param {{couponEligible?: boolean}} context whether this customer may use a
 *   first-order coupon (the caller checks order history in Firestore).
 * @return {object} quote with every amount in integer cents.
 */
function priceCart(cart, {couponEligible = false} = {}) {
  if (!cart || typeof cart !== "object") throw invalid("The cart is invalid.");

  const fulfillmentMethod = cart.fulfillmentMethod;
  if (fulfillmentMethod !== "delivery" && fulfillmentMethod !== "pickup") {
    throw invalid("The fulfillment method is invalid.");
  }
  if (!Array.isArray(cart.items) || cart.items.length === 0) {
    throw invalid("Your cart is empty.");
  }
  if (cart.items.length > MAX_CART_LINES) {
    throw invalid("Your cart has too many items.");
  }

  const items = cart.items.map(priceLine);
  const subtotalCents = items.reduce((sum, line) => sum + line.totalPriceCents, 0);

  const deliveryFeeCents = fulfillmentMethod === "delivery" ?
    catalog.deliveryFeeCents :
    0;

  // Coupons are either a percentage off the food subtotal or free delivery.
  const requestedCoupon = normalizeCoupon(cart.couponCode);
  let couponCode = null;
  let couponStatus = "none";
  let couponKind = null;
  let discountCents = 0;
  if (requestedCoupon) {
    const coupon = catalog.coupons[requestedCoupon];
    if (!coupon) {
      couponStatus = "invalid";
    } else if (coupon.firstOrderOnly && !couponEligible) {
      couponStatus = "not_eligible";
    } else if (coupon.freeDelivery && fulfillmentMethod !== "delivery") {
      couponStatus = "not_applicable";
    } else {
      couponStatus = "applied";
      couponCode = requestedCoupon;
      couponKind = coupon.freeDelivery ? "free_delivery" : "percent";
      discountCents = coupon.freeDelivery ?
        deliveryFeeCents :
        Math.round(subtotalCents * coupon.percentOff / 100);
    }
  }
  const serviceFeeCents = Math.round(
    subtotalCents * catalog.serviceFeeRateBasisPoints / 10000,
  );
  const totalCents = subtotalCents - discountCents + deliveryFeeCents +
    serviceFeeCents;

  return {
    currency: catalog.currency,
    fulfillmentMethod,
    items,
    subtotalCents,
    deliveryFeeCents,
    serviceFeeCents,
    discountCents,
    totalCents,
    couponCode,
    couponStatus,
    couponKind,
    meetsMinimum: subtotalCents >= catalog.minimumSubtotalCents,
    minimumSubtotalCents: catalog.minimumSubtotalCents,
  };
}

/** True when the coupon was requested and must be first-order only. */
function requestsFirstOrderCoupon(cart) {
  const code = normalizeCoupon(cart && cart.couponCode);
  const coupon = code && catalog.coupons[code];
  return Boolean(coupon && coupon.firstOrderOnly);
}

module.exports = {
  catalog,
  cleanText,
  priceCart,
  priceLine,
  requestsFirstOrderCoupon,
};

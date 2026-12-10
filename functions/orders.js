"use strict";

const {HttpsError} = require("firebase-functions/v2/https");
const {cleanText} = require("./pricing");

const ETA_MIN_MINUTES = 30;
const ETA_MAX_MINUTES = 40;
const ESTIMATE_MINUTES = 35;

const PICKUP = Object.freeze({
  storeName: "Civil Lines",
  address: "Hungry Spot Civil Lines pickup counter",
  instructions:
    "Show your order number at the counter when your meal is ready.",
});

function dollars(cents) {
  return cents / 100;
}

function orderNumberFor(orderId) {
  const shortId = orderId.length > 7 ? orderId.slice(-7) : orderId;
  return `HS-${shortId.toUpperCase()}`;
}

/** Validates the delivery/contact part of a placeOrder request. */
function validatedContact(raw, fulfillmentMethod) {
  const contact = raw && typeof raw === "object" ? raw : {};
  const receiverName = cleanText(contact.receiverName, "name", {
    required: true,
    max: 80,
  });
  const phone = cleanText(contact.phone, "phone number", {
    required: true,
    max: 32,
  });
  if (!/^\+?[0-9 ()-]{6,32}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "The phone number is invalid.");
  }
  const deliveryAddress = fulfillmentMethod === "pickup" ?
    `${PICKUP.storeName}, ${PICKUP.address}` :
    cleanText(contact.deliveryAddress, "delivery address", {required: true});

  return {
    receiverName,
    phone,
    deliveryAddress,
    landmark: cleanText(contact.landmark, "landmark"),
    deliveryNotes: cleanText(contact.deliveryNotes, "delivery notes"),
  };
}

/** Validates the payment method against the fulfillment method. */
function validatedPaymentMethod(value, fulfillmentMethod) {
  if (value === "card_payment") return value;
  if (value === "cash_on_delivery" && fulfillmentMethod === "delivery") {
    return value;
  }
  if (value === "cash_at_pickup" || value === "cash_on_delivery") {
    throw new HttpsError(
      "failed-precondition",
      "Pickup orders must be paid by card.",
    );
  }
  throw new HttpsError("invalid-argument", "The payment method is invalid.");
}

/**
 * Builds the Firestore order document from a server-side quote. Money is
 * stored both as integer cents (authoritative) and as dollars for the
 * existing order history screens.
 */
function buildOrderDocument({
  orderId,
  customerId,
  customerEmail,
  quote,
  contact,
  paymentMethod,
  paymentIntentId,
  paymentAmountCents,
  now,
  serverTimestamp,
  timestampFromDate,
}) {
  const isPickup = quote.fulfillmentMethod === "pickup";
  const estimate = timestampFromDate(
    new Date(now.getTime() + ESTIMATE_MINUTES * 60 * 1000),
  );

  return {
    orderNumber: orderNumberFor(orderId),
    customerId,
    customerEmail: customerEmail || null,
    receiverName: contact.receiverName,
    phone: contact.phone,
    fulfillmentMethod: quote.fulfillmentMethod,
    deliveryAddress: contact.deliveryAddress,
    ...(isPickup ? {
      pickupStoreName: PICKUP.storeName,
      pickupAddress: PICKUP.address,
      pickupInstructions: PICKUP.instructions,
    } : {}),
    landmark: contact.landmark,
    deliveryNotes: contact.deliveryNotes,
    paymentMethod,
    paymentStatus: paymentMethod === "card_payment" ? "paid" : "pending",
    ...(paymentIntentId ? {paymentIntentId, paymentAmountCents} : {}),
    status: "placed",
    currency: quote.currency,
    subtotalCents: quote.subtotalCents,
    deliveryFeeCents: quote.deliveryFeeCents,
    serviceFeeCents: quote.serviceFeeCents,
    discountCents: quote.discountCents,
    totalCents: quote.totalCents,
    subtotal: dollars(quote.subtotalCents),
    deliveryFee: dollars(quote.deliveryFeeCents),
    serviceFee: dollars(quote.serviceFeeCents),
    discount: dollars(quote.discountCents),
    total: dollars(quote.totalCents),
    couponCode: quote.couponCode,
    etaMinMinutes: ETA_MIN_MINUTES,
    etaMaxMinutes: ETA_MAX_MINUTES,
    [isPickup ? "estimatedReadyAt" : "estimatedDeliveryAt"]: estimate,
    items: quote.items.map((line) => ({
      menuItemId: line.menuItemId,
      name: line.name,
      quantity: line.quantity,
      size: line.size,
      addOns: line.addOns,
      instructions: line.instructions,
      unitPriceCents: line.unitPriceCents,
      totalPriceCents: line.totalPriceCents,
      unitPrice: dollars(line.unitPriceCents),
      totalPrice: dollars(line.totalPriceCents),
    })),
    statusHistory: {placed: serverTimestamp()},
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
}

/** The response returned to the app after an order is placed. */
function placedOrderResponse(orderId, order) {
  return {
    orderId,
    orderNumber: order.orderNumber,
    etaMinMinutes: order.etaMinMinutes,
    etaMaxMinutes: order.etaMaxMinutes,
    deliveryAddress: order.deliveryAddress,
    fulfillmentMethod: order.fulfillmentMethod,
    totalCents: order.totalCents,
  };
}

/** Clears the cart that was just ordered from the customer's draft state. */
function clearedCartUpdate(fulfillmentMethod, orderId, serverTimestamp) {
  const isPickup = fulfillmentMethod === "pickup";
  const update = {
    [isPickup ? "pickupCartItems" : "deliveryCartItems"]: [],
    [isPickup ? "pickupCartUpdatedAt" : "deliveryCartUpdatedAt"]:
      serverTimestamp(),
    lastOrderId: orderId,
    lastOrderAt: serverTimestamp(),
  };
  if (!isPickup) {
    update.cartItems = [];
    update.cartUpdatedAt = serverTimestamp();
  }
  return update;
}

module.exports = {
  PICKUP,
  buildOrderDocument,
  clearedCartUpdate,
  orderNumberFor,
  placedOrderResponse,
  validatedContact,
  validatedPaymentMethod,
};

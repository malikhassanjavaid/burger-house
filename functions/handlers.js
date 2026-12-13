"use strict";

/**
 * Hungry Spot server endpoints, independent of where they run.
 *
 * The same handlers are exposed as Firebase callable functions (index.js) and
 * as Vercel serverless functions (api/[name].js), so pricing, payments and
 * orders behave identically on both hosts.
 *
 * Each handler receives a callable-style request: {auth: {uid, token}, data}.
 */

const {HttpsError} = require("firebase-functions/v2/https");
const {FieldValue, Timestamp} = require("firebase-admin/firestore");

const {authenticatedUid, verifiedCustomerUid} = require("./auth_policy");
const {priceCart, requestsFirstOrderCoupon} = require("./pricing");
const {
  buildOrderDocument,
  clearedCartUpdate,
  placedOrderResponse,
  validatedContact,
  validatedPaymentMethod,
} = require("./orders");
const {assertInStock, soldOutIds} = require("./availability");
const {assertTransition, statusUpdate} = require("./order_status");
const {previousRange, summarizeOrders, validatedRange} = require("./analytics");

const ORDER_STATUSES = new Set([
  "preparing",
  "out_for_delivery",
  "ready_for_pickup",
  "delivered",
  "collected",
  "cancelled",
]);

const serverTimestamp = () => FieldValue.serverTimestamp();
const timestampFromDate = (date) => Timestamp.fromDate(date);

/** Public quote shape shared by quoteOrder and createPaymentIntent. */
function quoteResponse(quote) {
  return {
    items: quote.items.map((line) => ({
      menuItemId: line.menuItemId,
      quantity: line.quantity,
      size: line.size,
      unitPriceCents: line.unitPriceCents,
      totalPriceCents: line.totalPriceCents,
    })),
    subtotalCents: quote.subtotalCents,
    deliveryFeeCents: quote.deliveryFeeCents,
    serviceFeeCents: quote.serviceFeeCents,
    discountCents: quote.discountCents,
    totalCents: quote.totalCents,
    couponCode: quote.couponCode,
    couponStatus: quote.couponStatus,
    couponKind: quote.couponKind,
    meetsMinimum: quote.meetsMinimum,
    minimumSubtotalCents: quote.minimumSubtotalCents,
  };
}

/** Rejects quotes that must not be charged or turned into an order. */
function assertOrderable(quote) {
  if (!quote.meetsMinimum) {
    throw new HttpsError(
      "failed-precondition",
      `The minimum order is $${(quote.minimumSubtotalCents / 100).toFixed(2)}.`,
    );
  }
  if (quote.couponStatus === "invalid") {
    throw new HttpsError("failed-precondition", "That coupon code is not valid.");
  }
  if (quote.couponStatus === "not_applicable") {
    throw new HttpsError(
      "failed-precondition",
      "That code is for delivery orders only.",
    );
  }
  if (quote.couponStatus === "not_eligible") {
    throw new HttpsError(
      "failed-precondition",
      "That coupon is only valid on your first order.",
    );
  }
}

function rethrowUnexpected(error, logMessage, publicMessage) {
  if (error instanceof HttpsError) throw error;
  console.error(logMessage, error);
  throw new HttpsError("internal", publicMessage);
}

/**
 * @param {object} deps
 * @param {FirebaseFirestore.Firestore} deps.db Admin Firestore.
 * @param {object} deps.auth Admin Auth (used to delete accounts).
 * @param {() => object} deps.stripe Returns a configured Stripe client.
 * @return {object} the endpoint handlers, keyed by endpoint name.
 */
function createHandlers({db, auth, stripe}) {
  async function deleteQueryInBatches(query) {
    while (true) {
      const snapshot = await query.limit(400).get();
      if (snapshot.empty) return;

      const batch = db.batch();
      snapshot.docs.forEach((document) => batch.delete(document.ref));
      await batch.commit();

      if (snapshot.size < 400) return;
    }
  }

  function couponRedemptionRef(uid, couponCode) {
    return db.collection("couponRedemptions").doc(`${uid}_${couponCode}`);
  }

  /**
   * First-order coupons are only valid for customers with no previous orders
   * and no previous redemption of that coupon.
   */
  async function isCouponEligible(uid, cart) {
    if (!requestsFirstOrderCoupon(cart)) return false;
    const code = String(cart.couponCode).trim().toUpperCase();
    const [orders, redemption] = await Promise.all([
      db.collection("orders").where("customerId", "==", uid).limit(1).get(),
      couponRedemptionRef(uid, code).get(),
    ]);
    return orders.empty && !redemption.exists;
  }

  async function quoteFor(uid, cart) {
    const couponEligible = await isCouponEligible(uid, cart);
    return priceCart(cart, {couponEligible});
  }

  /** Loads the paid checkout for a card order after checking it with Stripe. */
  async function paidCheckout(uid, paymentIntentId) {
    if (!/^pi_[A-Za-z0-9_]+$/.test(paymentIntentId)) {
      throw new HttpsError("invalid-argument", "The payment reference is invalid.");
    }
    const intent = await stripe().paymentIntents.retrieve(paymentIntentId);
    if (intent.metadata.firebaseUid !== uid) {
      throw new HttpsError("permission-denied", "This payment belongs to another customer.");
    }
    if (intent.status !== "succeeded") {
      throw new HttpsError("failed-precondition", "The card payment is not complete.");
    }

    const checkoutId = intent.metadata.checkoutId;
    const checkout = checkoutId ?
      await db.collection("checkouts").doc(checkoutId).get() :
      null;
    if (!checkout || !checkout.exists) {
      throw new HttpsError(
        "failed-precondition",
        "This payment was not started from a Hungry Spot checkout.",
      );
    }
    const data = checkout.data();
    const paidCents = intent.amount_received || intent.amount;
    if (data.customerId !== uid ||
        data.paymentIntentId !== intent.id ||
        data.amountCents !== paidCents ||
        data.quote.totalCents !== paidCents ||
        intent.currency !== data.currency) {
      console.error("Checkout does not match Stripe payment", {
        uid,
        paymentIntentId,
        checkoutId,
      });
      throw new HttpsError("failed-precondition", "The payment does not match this order.");
    }
    return {checkoutRef: checkout.ref, quote: data.quote, paidCents, intent};
  }

  /** Prices a cart on the server so the app can show trusted totals. */
  async function quoteOrder(request) {
    const uid = verifiedCustomerUid(request);
    try {
      const quote = await quoteFor(uid, request.data && request.data.cart);
      return quoteResponse(quote);
    } catch (error) {
      rethrowUnexpected(error, "Unable to quote order", "Prices could not be loaded.");
    }
  }

  /**
   * Prices the cart on the server and starts a Stripe payment for exactly
   * that amount. The priced cart is stored in `checkouts` so placeOrder can
   * create the order from the same snapshot the customer paid for.
   */
  async function createPaymentIntent(request) {
    const uid = verifiedCustomerUid(request);
    const data = request.data || {};
    const idempotencyKey = String(data.idempotencyKey || "");
    if (!/^[A-Za-z0-9_-]{16,120}$/.test(idempotencyKey)) {
      throw new HttpsError("invalid-argument", "The payment request is invalid.");
    }
    if (!data.cart) {
      throw new HttpsError(
        "failed-precondition",
        "Please update Hungry Spot to the latest version to pay by card.",
      );
    }

    try {
      const quote = await quoteFor(uid, data.cart);
      assertOrderable(quote);
      // Checked before charging. Once a customer has paid, the order is kept
      // even if an item sells out a moment later.
      assertInStock(quote, await soldOutIds(db));

      const checkoutRef = db.collection("checkouts")
        .doc(`${uid}_${idempotencyKey}`);
      const intent = await stripe().paymentIntents.create(
        {
          amount: quote.totalCents,
          currency: quote.currency,
          payment_method_types: ["card"],
          metadata: {
            firebaseUid: uid,
            fulfillmentMethod: quote.fulfillmentMethod,
            checkoutId: checkoutRef.id,
            app: "hungry_spot",
          },
        },
        {idempotencyKey: `${uid}_${idempotencyKey}`},
      );

      await checkoutRef.set({
        customerId: uid,
        paymentIntentId: intent.id,
        amountCents: quote.totalCents,
        currency: quote.currency,
        quote,
        status: "pending",
        createdAt: serverTimestamp(),
      });

      return {
        paymentIntentClientSecret: intent.client_secret,
        paymentIntentId: intent.id,
        amountCents: quote.totalCents,
        quote: quoteResponse(quote),
      };
    } catch (error) {
      rethrowUnexpected(
        error,
        "Unable to create Stripe PaymentIntent",
        "The secure payment could not be started.",
      );
    }
  }

  async function verifyPaymentIntent(request) {
    const uid = verifiedCustomerUid(request);
    const paymentIntentId = String(request.data && request.data.paymentIntentId || "");
    if (!/^pi_[A-Za-z0-9_]+$/.test(paymentIntentId)) {
      throw new HttpsError("invalid-argument", "The payment reference is invalid.");
    }

    try {
      const intent = await stripe().paymentIntents.retrieve(paymentIntentId);
      if (intent.metadata.firebaseUid !== uid) {
        throw new HttpsError("permission-denied", "This payment belongs to another customer.");
      }
      if (intent.status !== "succeeded") {
        throw new HttpsError("failed-precondition", "The card payment is not complete.");
      }

      await db.collection("stripePayments").doc(intent.id).set({
        customerId: uid,
        amountCents: intent.amount_received || intent.amount,
        currency: intent.currency,
        fulfillmentMethod: intent.metadata.fulfillmentMethod,
        status: intent.status,
        verifiedAt: serverTimestamp(),
      }, {merge: true});

      return {
        status: intent.status,
        amountCents: intent.amount_received || intent.amount,
        currency: intent.currency,
      };
    } catch (error) {
      rethrowUnexpected(
        error,
        "Unable to verify Stripe PaymentIntent",
        "The secure payment could not be verified.",
      );
    }
  }

  /**
   * Creates an order. Prices always come from the server: cash orders are
   * priced here, card orders use the checkout snapshot the customer paid
   * for. Card orders use the PaymentIntent id as the order id, so a payment
   * can never be used for more than one order and retries are safe.
   */
  async function placeOrder(request) {
    const uid = verifiedCustomerUid(request);
    const data = request.data || {};
    const customerEmail = request.auth.token.email;

    try {
      if (data.paymentMethod === "card_payment") {
        const {checkoutRef, quote, paidCents, intent} = await paidCheckout(
          uid,
          String(data.paymentIntentId || ""),
        );
        const contact = validatedContact(data.contact, quote.fulfillmentMethod);
        const orderRef = db.collection("orders").doc(intent.id);

        return await db.runTransaction(async (tx) => {
          const existing = await tx.get(orderRef);
          if (existing.exists) {
            if (existing.data().customerId !== uid) {
              throw new HttpsError("permission-denied", "This order belongs to another customer.");
            }
            return placedOrderResponse(orderRef.id, existing.data());
          }

          const order = buildOrderDocument({
            orderId: orderRef.id,
            customerId: uid,
            customerEmail,
            quote,
            contact,
            paymentMethod: "card_payment",
            paymentIntentId: intent.id,
            paymentAmountCents: paidCents,
            now: new Date(),
            serverTimestamp,
            timestampFromDate,
          });
          tx.create(orderRef, order);
          tx.update(checkoutRef, {
            status: "completed",
            orderId: orderRef.id,
            completedAt: serverTimestamp(),
          });
          tx.set(db.collection("stripePayments").doc(intent.id), {
            customerId: uid,
            amountCents: paidCents,
            currency: intent.currency,
            fulfillmentMethod: quote.fulfillmentMethod,
            status: intent.status,
            orderId: orderRef.id,
            verifiedAt: serverTimestamp(),
          }, {merge: true});
          if (requestsFirstOrderCoupon({couponCode: quote.couponCode})) {
            tx.set(couponRedemptionRef(uid, quote.couponCode), {
              customerId: uid,
              couponCode: quote.couponCode,
              orderId: orderRef.id,
              redeemedAt: serverTimestamp(),
            });
          }
          tx.set(
            db.collection("users").doc(uid),
            clearedCartUpdate(quote.fulfillmentMethod, orderRef.id, serverTimestamp),
            {merge: true},
          );
          return placedOrderResponse(orderRef.id, order);
        });
      }

      // Cash on delivery. A client-generated request id makes retries safe:
      // sending the same order again (e.g. after a network timeout) returns
      // the order that was already created instead of creating a second one.
      const requestId = data.requestId === undefined ? null : String(data.requestId);
      if (requestId !== null && !/^[A-Za-z0-9_-]{16,64}$/.test(requestId)) {
        throw new HttpsError("invalid-argument", "The order request is invalid.");
      }
      const orderRef = requestId ?
        db.collection("orders").doc(`cash_${uid}_${requestId}`) :
        db.collection("orders").doc();
      if (requestId) {
        const existing = await orderRef.get();
        if (existing.exists) return placedOrderResponse(orderRef.id, existing.data());
      }

      const quote = priceCart(data.cart, {
        couponEligible: await isCouponEligible(uid, data.cart),
      });
      assertOrderable(quote);
      assertInStock(quote, await soldOutIds(db));
      const paymentMethod = validatedPaymentMethod(
        data.paymentMethod,
        quote.fulfillmentMethod,
      );
      if (data.expectedTotalCents !== undefined &&
          data.expectedTotalCents !== quote.totalCents) {
        throw new HttpsError(
          "aborted",
          "Prices have changed. Please review your order total and try again.",
        );
      }
      const contact = validatedContact(data.contact, quote.fulfillmentMethod);

      return await db.runTransaction(async (tx) => {
        if (requestId) {
          const existing = await tx.get(orderRef);
          if (existing.exists) {
            return placedOrderResponse(orderRef.id, existing.data());
          }
        }
        if (requestsFirstOrderCoupon({couponCode: quote.couponCode})) {
          // Re-check inside the transaction so two simultaneous orders can't
          // both use a first-order coupon.
          const redemptionRef = couponRedemptionRef(uid, quote.couponCode);
          const [redemption, previousOrders] = await Promise.all([
            tx.get(redemptionRef),
            tx.get(db.collection("orders").where("customerId", "==", uid).limit(1)),
          ]);
          if (redemption.exists || !previousOrders.empty) {
            throw new HttpsError(
              "failed-precondition",
              "That coupon is only valid on your first order.",
            );
          }
          tx.create(redemptionRef, {
            customerId: uid,
            couponCode: quote.couponCode,
            orderId: orderRef.id,
            redeemedAt: serverTimestamp(),
          });
        }

        const order = buildOrderDocument({
          orderId: orderRef.id,
          customerId: uid,
          customerEmail,
          quote,
          contact,
          paymentMethod,
          now: new Date(),
          serverTimestamp,
          timestampFromDate,
        });
        tx.create(orderRef, order);
        tx.set(
          db.collection("users").doc(uid),
          clearedCartUpdate(quote.fulfillmentMethod, orderRef.id, serverTimestamp),
          {merge: true},
        );
        return placedOrderResponse(orderRef.id, order);
      });
    } catch (error) {
      rethrowUnexpected(error, "Unable to place order", "The order could not be placed.");
    }
  }

  /**
   * Kitchen dashboard: moves an order to its next status. Only accounts
   * listed in the server-only `admins` collection may call it. Cancelling a
   * paid card order refunds it in Stripe first.
   */
  /** Staff accounts are listed in the server-only `admins` collection. */
  async function assertAdmin(uid) {
    const admin = await db.collection("admins").doc(uid).get();
    if (!admin.exists) {
      throw new HttpsError("permission-denied", "Only Hungry Spot staff can do this.");
    }
  }

  /** Manager dashboard: sales figures for a date range (staff only). */
  async function salesSummary(request) {
    const uid = authenticatedUid(request);
    const range = validatedRange(request.data);
    try {
      await assertAdmin(uid);
      const summaryFor = async (period) => {
        const snapshot = await db.collection("orders")
          .where("createdAt", ">=", Timestamp.fromMillis(period.from))
          .where("createdAt", "<", Timestamp.fromMillis(period.to))
          .get();
        return summarizeOrders(snapshot.docs.map((doc) => doc.data()), period);
      };
      const [current, before] = await Promise.all([
        summaryFor(range),
        summaryFor(previousRange(range)),
      ]);
      return {
        ...current,
        previous: {revenueCents: before.revenueCents, orders: before.orders},
      };
    } catch (error) {
      rethrowUnexpected(
        error,
        "Unable to build sales summary",
        "Sales figures could not be loaded.",
      );
    }
  }

  async function updateOrderStatus(request) {
    const uid = authenticatedUid(request);
    const data = request.data || {};
    const orderId = String(data.orderId || "");
    const status = String(data.status || "");
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(orderId) || !ORDER_STATUSES.has(status)) {
      throw new HttpsError("invalid-argument", "The status update is invalid.");
    }

    try {
      await assertAdmin(uid);

      const orderRef = db.collection("orders").doc(orderId);
      const snapshot = await orderRef.get();
      if (!snapshot.exists) {
        throw new HttpsError("not-found", "This order no longer exists.");
      }
      const order = snapshot.data();
      assertTransition(order, status);

      let refunded = false;
      if (status === "cancelled" &&
          order.paymentMethod === "card_payment" &&
          order.paymentStatus === "paid" &&
          order.paymentIntentId) {
        await stripe().refunds.create(
          {payment_intent: order.paymentIntentId},
          {idempotencyKey: `refund_${orderId}`},
        );
        refunded = true;
      }

      return await db.runTransaction(async (tx) => {
        const fresh = await tx.get(orderRef);
        assertTransition(fresh.data(), status);
        tx.update(orderRef, statusUpdate(fresh.data(), status, {
          serverTimestamp,
          refunded,
        }));
        return {orderId, status, refunded};
      });
    } catch (error) {
      rethrowUnexpected(error, "Unable to update order status", "The order could not be updated.");
    }
  }

  async function deleteAccount(request) {
    const uid = authenticatedUid(request);

    try {
      await deleteQueryInBatches(
        db.collection("orders").where("customerId", "==", uid),
      );
      await deleteQueryInBatches(
        db.collection("stripePayments").where("customerId", "==", uid),
      );
      await deleteQueryInBatches(
        db.collection("checkouts").where("customerId", "==", uid),
      );
      await db.collection("users").doc(uid).delete();
      await db.collection("staffProfiles").doc(uid).delete();

      try {
        await auth.deleteUser(uid);
      } catch (error) {
        if (error && error.code !== "auth/user-not-found") throw error;
      }

      return {status: "deleted"};
    } catch (error) {
      console.error("Unable to delete Hungry Spot account", {uid, error});
      throw new HttpsError(
        "failed-precondition",
        "The account could not be deleted yet.",
      );
    }
  }

  return {
    quoteOrder,
    salesSummary,
    updateOrderStatus,
    createPaymentIntent,
    verifyPaymentIntent,
    placeOrder,
    deleteAccount,
  };
}

/** Endpoints that need the Stripe secret key. */
const STRIPE_ENDPOINTS = new Set([
  "createPaymentIntent",
  "verifyPaymentIntent",
  "placeOrder",
  "updateOrderStatus",
]);

module.exports = {STRIPE_ENDPOINTS, createHandlers};

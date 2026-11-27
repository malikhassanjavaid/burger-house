"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");
const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {
  getFirestore,
  FieldValue,
  Timestamp,
} = require("firebase-admin/firestore");
const Stripe = require("stripe");

const {
  authenticatedUid,
  verifiedCustomerUid,
} = require("./auth_policy");
const {priceCart, requestsFirstOrderCoupon} = require("./pricing");
const {
  buildOrderDocument,
  clearedCartUpdate,
  placedOrderResponse,
  validatedContact,
  validatedPaymentMethod,
} = require("./orders");

initializeApp();

const stripeSecretKey = defineSecret("STRIPE_SECRET_KEY");
const db = getFirestore();

const serverTimestamp = () => FieldValue.serverTimestamp();
const timestampFromDate = (date) => Timestamp.fromDate(date);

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
  if (quote.couponStatus === "not_eligible") {
    throw new HttpsError(
      "failed-precondition",
      "That coupon is only valid on your first order.",
    );
  }
}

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
    meetsMinimum: quote.meetsMinimum,
    minimumSubtotalCents: quote.minimumSubtotalCents,
  };
}

function rethrowUnexpected(error, logMessage, publicMessage) {
  if (error instanceof HttpsError) throw error;
  console.error(logMessage, error);
  throw new HttpsError("internal", publicMessage);
}

/** Prices a cart on the server so the app can show trusted totals. */
exports.quoteOrder = onCall(async (request) => {
  const uid = verifiedCustomerUid(request);
  try {
    const quote = await quoteFor(uid, request.data && request.data.cart);
    return quoteResponse(quote);
  } catch (error) {
    rethrowUnexpected(error, "Unable to quote order", "Prices could not be loaded.");
  }
});

/**
 * Prices the cart on the server and starts a Stripe payment for exactly that
 * amount. The priced cart is stored in `checkouts` so placeOrder can create
 * the order from the same server-side snapshot the customer paid for.
 */
exports.createPaymentIntent = onCall(
  {secrets: [stripeSecretKey]},
  async (request) => {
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

      const checkoutRef = db.collection("checkouts")
        .doc(`${uid}_${idempotencyKey}`);
      const stripe = new Stripe(stripeSecretKey.value());
      const intent = await stripe.paymentIntents.create(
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
  },
);

exports.verifyPaymentIntent = onCall(
  {secrets: [stripeSecretKey]},
  async (request) => {
    const uid = verifiedCustomerUid(request);
    const paymentIntentId = String(request.data && request.data.paymentIntentId || "");
    if (!/^pi_[A-Za-z0-9_]+$/.test(paymentIntentId)) {
      throw new HttpsError("invalid-argument", "The payment reference is invalid.");
    }

    const stripe = new Stripe(stripeSecretKey.value());
    try {
      const intent = await stripe.paymentIntents.retrieve(paymentIntentId);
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
        verifiedAt: FieldValue.serverTimestamp(),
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
  },
);

/** Loads the paid checkout for a card order after checking it with Stripe. */
async function paidCheckout(uid, paymentIntentId) {
  if (!/^pi_[A-Za-z0-9_]+$/.test(paymentIntentId)) {
    throw new HttpsError("invalid-argument", "The payment reference is invalid.");
  }
  const stripe = new Stripe(stripeSecretKey.value());
  const intent = await stripe.paymentIntents.retrieve(paymentIntentId);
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

/**
 * Creates an order. Prices always come from the server: cash orders are
 * priced here, card orders use the checkout snapshot the customer paid for.
 * Card orders use the PaymentIntent id as the order id, so a payment can
 * never be used for more than one order and retries are safe.
 */
exports.placeOrder = onCall(
  {secrets: [stripeSecretKey]},
  async (request) => {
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
          if (quote.couponCode) {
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

      // Cash on delivery.
      const quote = priceCart(data.cart, {
        couponEligible: await isCouponEligible(uid, data.cart),
      });
      assertOrderable(quote);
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
      const orderRef = db.collection("orders").doc();

      return await db.runTransaction(async (tx) => {
        if (quote.couponCode) {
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
  },
);

exports.deleteAccount = onCall(async (request) => {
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

    try {
      await getAuth().deleteUser(uid);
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
});

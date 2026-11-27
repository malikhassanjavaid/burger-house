"use strict";

/**
 * Firebase Cloud Functions entry point.
 *
 * Deploying these requires the Firebase Blaze plan. The same endpoints are
 * also served for free from Vercel (see api/[name].js); both use handlers.js.
 */

const {onCall} = require("firebase-functions/v2/https");
const {defineSecret} = require("firebase-functions/params");
const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");
const Stripe = require("stripe");

const {STRIPE_ENDPOINTS, createHandlers} = require("./handlers");

initializeApp();

const stripeSecretKey = defineSecret("STRIPE_SECRET_KEY");
const handlers = createHandlers({
  db: getFirestore(),
  auth: getAuth(),
  stripe: () => new Stripe(stripeSecretKey.value()),
});

for (const [name, handler] of Object.entries(handlers)) {
  exports[name] = STRIPE_ENDPOINTS.has(name) ?
    onCall({secrets: [stripeSecretKey]}, handler) :
    onCall(handler);
}

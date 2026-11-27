"use strict";

/**
 * Vercel serverless entry point: POST /api/<endpoint>
 * (quoteOrder, createPaymentIntent, verifyPaymentIntent, placeOrder,
 * deleteAccount).
 *
 * Required Vercel environment variables:
 *   FIREBASE_SERVICE_ACCOUNT  the Firebase service account key JSON
 *   STRIPE_SECRET_KEY         the Stripe secret key (sk_test_... for demos)
 */

const {cert, getApps, initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore} = require("firebase-admin/firestore");
const Stripe = require("stripe");

const {createHandlers} = require("../handlers");
const {handleHttpRequest} = require("../http_adapter");

let handlers;
let auth;

function setUp() {
  if (handlers) return;
  const serviceAccount = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!serviceAccount) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT is not set.");
  }
  if (!getApps().length) {
    initializeApp({credential: cert(JSON.parse(serviceAccount))});
  }
  auth = getAuth();
  let stripeClient;
  handlers = createHandlers({
    db: getFirestore(),
    auth,
    stripe: () => {
      if (!process.env.STRIPE_SECRET_KEY) {
        throw new Error("STRIPE_SECRET_KEY is not set.");
      }
      stripeClient = stripeClient || new Stripe(process.env.STRIPE_SECRET_KEY);
      return stripeClient;
    },
  });
}

module.exports = async (req, res) => {
  try {
    setUp();
  } catch (error) {
    console.error("Hungry Spot API is not configured", error.message);
    return res.status(500).json({
      error: {status: "INTERNAL", message: "The server is not configured yet."},
    });
  }

  return handleHttpRequest(req, res, {
    name: String(req.query.name || ""),
    handlers,
    verifyIdToken: (token) => auth.verifyIdToken(token),
  });
};

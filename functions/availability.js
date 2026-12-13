"use strict";

const {HttpsError} = require("firebase-functions/v2/https");

/**
 * Managers switch menu items off in the dashboard. The ids are kept in one
 * document, `menu/availability`, which customers follow live.
 */
async function soldOutIds(db) {
  const snapshot = await db.collection("menu").doc("availability").get();
  const ids = snapshot.exists && snapshot.data().soldOut;
  return new Set(Array.isArray(ids) ? ids : []);
}

/** Rejects a quote that contains anything the manager has switched off. */
function assertInStock(quote, soldOut) {
  const names = [...new Set(
    quote.items
      .filter((line) => soldOut.has(line.menuItemId))
      .map((line) => line.name),
  )];
  if (names.length === 0) return;
  throw new HttpsError(
    "failed-precondition",
    names.length === 1 ?
      `${names[0]} has just sold out. Please remove it from your cart.` :
      `${names.join(", ")} have just sold out. Please remove them from your cart.`,
  );
}

module.exports = {assertInStock, soldOutIds};

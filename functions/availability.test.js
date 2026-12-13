"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const {assertInStock, soldOutIds} = require("./availability");

const dbWith = (data) => ({
  collection: (name) => ({
    doc: (id) => ({
      get: async () => {
        assert.equal(`${name}/${id}`, "menu/availability");
        return {exists: data !== undefined, data: () => data};
      },
    }),
  }),
});

const quote = {
  items: [
    {menuItemId: "cola", name: "Classic Cola"},
    {menuItemId: "cola", name: "Classic Cola"},
    {menuItemId: "fries", name: "Golden Fries"},
  ],
};

test("everything is in stock until a manager says otherwise", async () => {
  assert.equal((await soldOutIds(dbWith(undefined))).size, 0);
  assert.equal((await soldOutIds(dbWith({soldOut: "cola"}))).size, 0);
  assertInStock(quote, new Set());
  assertInStock(quote, new Set(["brownie"]));
});

test("orders with sold out items are refused by name", async () => {
  const soldOut = await soldOutIds(dbWith({soldOut: ["cola"]}));
  assert.throws(() => assertInStock(quote, soldOut), (error) =>
    error.code === "failed-precondition" &&
    /^Classic Cola has just sold out/.test(error.message));
  assert.throws(
    () => assertInStock(quote, new Set(["cola", "fries"])),
    /Classic Cola, Golden Fries have just sold out/,
  );
});

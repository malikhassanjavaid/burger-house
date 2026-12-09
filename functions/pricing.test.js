"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const {priceCart, requestsFirstOrderCoupon} = require("./pricing");
const {
  buildOrderDocument,
  clearedCartUpdate,
  validatedContact,
  validatedPaymentMethod,
} = require("./orders");

function cart(items, extra = {}) {
  return {fulfillmentMethod: "delivery", items, ...extra};
}

const invalidArgument = (error) => error.code === "invalid-argument";

test("prices a plain item from the server catalog", () => {
  const quote = priceCart(cart([
    {menuItemId: "classic-smash", quantity: 2, size: "Single", addOns: []},
  ]));
  assert.equal(quote.items[0].unitPriceCents, 749);
  assert.equal(quote.subtotalCents, 1498);
  assert.equal(quote.deliveryFeeCents, 150);
  assert.equal(quote.serviceFeeCents, 75); // 5% of 14.98, rounded
  assert.equal(quote.discountCents, 0);
  assert.equal(quote.totalCents, 1498 + 150 + 75);
});

test("ignores any price the client sends", () => {
  const quote = priceCart(cart([{
    menuItemId: "cheese-pizza",
    quantity: 1,
    size: "Medium",
    addOns: ["Pan crust"],
    unitPrice: 0.01,
    unitPriceCents: 1,
    totalPrice: 0.01,
  }], {subtotal: 0.01, total: 0.5}));
  assert.equal(quote.items[0].unitPriceCents, 1099 + 400);
});

test("adds size, crust and topping prices", () => {
  const quote = priceCart(cart([{
    menuItemId: "pepperoni-pizza",
    quantity: 1,
    size: "Large",
    addOns: ["Cheese Stuffed crust", "Fresh Mushrooms", "Sliced Jalapeños", "Mozzarella"],
  }]));
  assert.equal(quote.items[0].unitPriceCents, 1249 + 700 + 300 + 125 + 100);
});

test("patty choices only apply to supported burgers", () => {
  const smash = priceCart(cart([
    {menuItemId: "classic-smash", quantity: 1, size: "Triple", addOns: []},
  ]));
  assert.equal(smash.items[0].unitPriceCents, 749 + 450);
  assert.throws(() => priceCart(cart([
    {menuItemId: "fish-burger", quantity: 1, size: "Triple", addOns: []},
  ])), invalidArgument);
});

test("rejects unknown items, sizes, add-ons and quantities", () => {
  const cases = [
    {menuItemId: "free-burger", quantity: 1},
    {menuItemId: "fries", quantity: 1, size: "Giant"},
    {menuItemId: "fries", quantity: 1, size: "Regular", addOns: ["Gold leaf"]},
    {
      menuItemId: "cheese-pizza",
      quantity: 1,
      size: "Small",
      addOns: ["Pan crust", "Thin & Crispy crust"],
    },
    {menuItemId: "cheese-pizza", quantity: 1, size: "Small", addOns: ["Mozzarella", "Mozzarella"]},
    {menuItemId: "fries", quantity: 0},
    {menuItemId: "fries", quantity: -3},
    {menuItemId: "fries", quantity: 1.5},
    {menuItemId: "fries", quantity: 51},
  ];
  for (const line of cases) {
    assert.throws(() => priceCart(cart([line])), invalidArgument, JSON.stringify(line));
  }
  assert.throws(() => priceCart(cart([])), invalidArgument);
  assert.throws(
    () => priceCart({fulfillmentMethod: "drone", items: [{menuItemId: "fries", quantity: 1}]}),
    invalidArgument,
  );
});

test("deal choices are accepted but never change the deal price", () => {
  const quote = priceCart(cart([{
    menuItemId: "wow-pizza-deal",
    quantity: 1,
    size: "Bundle",
    addOns: ["2 Medium Pizzas", "3 Chilled Drinks", "Pizza: Pepperoni Pizza", "Drink: Coke"],
  }]));
  assert.equal(quote.items[0].size, "Meal Deal");
  assert.equal(quote.items[0].unitPriceCents, 2499);
});

test("pickup orders have no delivery fee", () => {
  const quote = priceCart({
    fulfillmentMethod: "pickup",
    items: [{menuItemId: "fries", quantity: 2, size: "Regular"}],
  });
  assert.equal(quote.deliveryFeeCents, 0);
  assert.equal(quote.totalCents, 598 + 30);
});

test("first-order coupon applies only when the server says eligible", () => {
  const items = [{menuItemId: "cheese-pizza", quantity: 1, size: "Small", addOns: ["Pan crust"]}];
  const eligible = priceCart(cart(items, {couponCode: " burger10 "}), {couponEligible: true});
  assert.equal(eligible.couponStatus, "applied");
  assert.equal(eligible.couponCode, "BURGER10");
  assert.equal(eligible.discountCents, 110);
  assert.equal(eligible.totalCents, 1099 - 110 + 150 + 55);

  const repeat = priceCart(cart(items, {couponCode: "BURGER10"}), {couponEligible: false});
  assert.equal(repeat.couponStatus, "not_eligible");
  assert.equal(repeat.discountCents, 0);

  const fake = priceCart(cart(items, {couponCode: "FREEFOOD"}), {couponEligible: true});
  assert.equal(fake.couponStatus, "invalid");
  assert.equal(fake.discountCents, 0);

  assert.equal(requestsFirstOrderCoupon(cart(items, {couponCode: "burger10"})), true);
  assert.equal(requestsFirstOrderCoupon(cart(items, {couponCode: "FREEFOOD"})), false);
});

test("flags carts below the minimum order", () => {
  const quote = priceCart(cart([{menuItemId: "cola", quantity: 1}]));
  assert.equal(quote.meetsMinimum, false);
});

test("pickup orders cannot be paid in cash", () => {
  assert.equal(validatedPaymentMethod("cash_on_delivery", "delivery"), "cash_on_delivery");
  assert.equal(validatedPaymentMethod("card_payment", "pickup"), "card_payment");
  assert.throws(
    () => validatedPaymentMethod("cash_at_pickup", "pickup"),
    (error) => error.code === "failed-precondition",
  );
  assert.throws(() => validatedPaymentMethod("crypto", "delivery"), invalidArgument);
});

test("contact details are validated and pickup uses the store address", () => {
  const contact = validatedContact({
    receiverName: " Sam ",
    phone: "+92 300 1234567",
    deliveryAddress: "ignored",
  }, "pickup");
  assert.equal(contact.receiverName, "Sam");
  assert.match(contact.deliveryAddress, /Civil Lines/);
  assert.throws(
    () => validatedContact({receiverName: "Sam", phone: "call me"}, "delivery"),
    invalidArgument,
  );
  assert.throws(
    () => validatedContact({receiverName: "Sam", phone: "+923001234567"}, "delivery"),
    invalidArgument,
  );
});

test("order documents store server amounts in cents and dollars", () => {
  const quote = priceCart(cart([
    {menuItemId: "fries", quantity: 2, size: "Large"},
  ]));
  const order = buildOrderDocument({
    orderId: "pi_3abcDEF1234567",
    customerId: "customer-1",
    customerEmail: "c@example.com",
    quote,
    contact: validatedContact(
      {receiverName: "Sam", phone: "+923001234567", deliveryAddress: "1 Road"},
      "delivery",
    ),
    paymentMethod: "card_payment",
    paymentIntentId: "pi_3abcDEF1234567",
    paymentAmountCents: quote.totalCents,
    now: new Date("2026-11-22T10:00:00Z"),
    serverTimestamp: () => "server-time",
    timestampFromDate: (date) => date.toISOString(),
  });
  assert.equal(order.orderNumber, "HS-1234567");
  assert.equal(order.status, "placed");
  assert.equal(order.paymentStatus, "paid");
  assert.equal(order.subtotalCents, 2 * (299 + 150));
  assert.equal(order.subtotal, 8.98);
  assert.equal(order.total, order.totalCents / 100);
  assert.equal(order.items[0].unitPrice, 4.49);
  assert.equal(order.estimatedDeliveryAt, "2026-11-22T10:35:00.000Z");

  const cleared = clearedCartUpdate("delivery", "order-1", () => "now");
  assert.deepEqual(cleared.deliveryCartItems, []);
  assert.deepEqual(cleared.cartItems, []);
});

test("HUNGRY10 gives 10% off for any customer, any time", () => {
  const items = [{menuItemId: "cheese-pizza", quantity: 1, size: "Small", addOns: ["Pan crust"]}];
  const returning = priceCart(cart(items, {couponCode: "hungry10"}), {couponEligible: false});
  assert.equal(returning.couponStatus, "applied");
  assert.equal(returning.couponKind, "percent");
  assert.equal(returning.discountCents, 110);
  assert.equal(requestsFirstOrderCoupon(cart(items, {couponCode: "HUNGRY10"})), false);
});

test("HUNGRYFD removes the delivery fee and only works for delivery", () => {
  const items = [{menuItemId: "fries", quantity: 2, size: "Regular"}];
  const delivery = priceCart(cart(items, {couponCode: "HUNGRYFD"}));
  assert.equal(delivery.couponStatus, "applied");
  assert.equal(delivery.couponKind, "free_delivery");
  assert.equal(delivery.discountCents, delivery.deliveryFeeCents);
  assert.equal(delivery.totalCents, delivery.subtotalCents + delivery.serviceFeeCents);

  const pickup = priceCart({
    fulfillmentMethod: "pickup",
    items,
    couponCode: "HUNGRYFD",
  });
  assert.equal(pickup.couponStatus, "not_applicable");
  assert.equal(pickup.discountCents, 0);
});

"use strict";

const fs = require("node:fs");
const path = require("node:path");
const {after, before, beforeEach, test} = require("node:test");

const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const {
  Bytes,
  addDoc,
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
} = require("firebase/firestore");

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: "hungry-spot-phone-rules-test",
    firestore: {
      rules: fs.readFileSync(
        path.join(__dirname, "..", "firestore.rules"),
        "utf8",
      ),
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
});

after(async () => {
  await testEnv.cleanup();
});

function validCashOrder(customerId) {
  return {
    customerId,
    status: "placed",
    fulfillmentMethod: "delivery",
    paymentMethod: "cash_on_delivery",
    paymentStatus: "pending",
    orderNumber: "HS-TEST-1",
    customerEmail: "customer@example.com",
    receiverName: "Customer",
    phone: "+923001234567",
    deliveryAddress: "Test address",
    items: [{id: "burger-1", quantity: 1}],
    subtotal: 10,
    deliveryFee: 2,
    serviceFee: 1,
    discount: 0,
    etaMinMinutes: 30,
    etaMaxMinutes: 40,
    total: 13,
  };
}

test("private profiles require ownership and a verified phone claim", async () => {
  const verified = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();
  const unverified = testEnv.authenticatedContext("customer-1").firestore();
  const other = testEnv.authenticatedContext("customer-2", {
    phone_number: "+923009999999",
  }).firestore();

  await assertSucceeds(setDoc(doc(verified, "users/customer-1"), {
    uid: "customer-1",
    phone: "+923001234567",
  }));
  await assertFails(setDoc(doc(unverified, "users/customer-1"), {
    uid: "customer-1",
  }));
  await assertFails(getDoc(doc(other, "users/customer-1")));
});

test("private orders require ownership and a verified phone claim", async () => {
  const verified = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();
  const unverified = testEnv.authenticatedContext("customer-1").firestore();
  const other = testEnv.authenticatedContext("customer-2", {
    phone_number: "+923009999999",
  }).firestore();

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "orders/order-2"),
      validCashOrder("customer-2"));
  });
  await assertFails(getDoc(doc(verified, "orders/order-2")));
  await assertFails(getDoc(doc(unverified, "orders/order-2")));
  await assertSucceeds(getDoc(doc(other, "orders/order-2")));
});

test("clients can never create or change orders, even with valid totals", async () => {
  const verified = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();

  // A well-formed order is still rejected: only placeOrder may write orders.
  await assertFails(addDoc(
    collection(verified, "orders"),
    validCashOrder("customer-1"),
  ));
  // The old attack: a tiny total that still "adds up".
  await assertFails(setDoc(doc(verified, "orders/cheap"), {
    ...validCashOrder("customer-1"),
    subtotal: 5,
    deliveryFee: 0,
    serviceFee: 0,
    discount: 4.5,
    total: 0.5,
  }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "orders/order-1"),
      validCashOrder("customer-1"));
  });
  await assertFails(setDoc(doc(verified, "orders/order-1"), {
    ...validCashOrder("customer-1"),
    total: 0.5,
  }));
});

test("checkouts, payments and coupon redemptions are server-only", async () => {
  const verified = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();
  for (const path of [
    "checkouts/customer-1_key",
    "stripePayments/pi_123",
    "couponRedemptions/customer-1_BURGER10",
  ]) {
    await assertFails(setDoc(doc(verified, path), {customerId: "customer-1"}));
    await assertFails(getDoc(doc(verified, path)));
  }
});

test("signed-out clients still cannot access private customer data", async () => {
  const anonymous = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(anonymous, "users/customer-1")));
  await assertFails(addDoc(
    collection(anonymous, "orders"),
    validCashOrder("customer-1"),
  ));
});

test("staff can read every order but cannot change one or promote themselves", async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "admins/staff-1"), {name: "Kitchen"});
    await setDoc(doc(context.firestore(), "orders/order-9"),
      validCashOrder("customer-9"));
  });
  const staff = testEnv.authenticatedContext("staff-1").firestore();
  const customer = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();

  await assertSucceeds(getDoc(doc(staff, "orders/order-9")));
  await assertSucceeds(getDoc(doc(staff, "admins/staff-1")));
  await assertFails(setDoc(doc(staff, "orders/order-9"), {
    ...validCashOrder("customer-9"),
    status: "delivered",
  }));

  await assertFails(getDoc(doc(customer, "orders/order-9")));
  await assertSucceeds(getDoc(doc(customer, "admins/customer-1")));
  await assertFails(getDoc(doc(customer, "admins/staff-1")));
  await assertFails(setDoc(doc(customer, "admins/customer-1"), {name: "Me"}));
});

test("staff can save only their own small dashboard photo", async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "admins/staff-1"), {name: "Kitchen"});
    await setDoc(doc(context.firestore(), "admins/staff-2"), {name: "Owner"});
  });
  const staff = testEnv.authenticatedContext("staff-1").firestore();
  const other = testEnv.authenticatedContext("staff-2").firestore();
  const customer = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();
  const photo = (size) => ({photo: Bytes.fromUint8Array(new Uint8Array(size))});

  await assertSucceeds(getDoc(doc(staff, "staffProfiles/staff-1")));
  await assertSucceeds(setDoc(doc(staff, "staffProfiles/staff-1"), photo(30000)));
  await assertFails(setDoc(doc(staff, "staffProfiles/staff-1"), photo(300000)));
  await assertFails(setDoc(doc(staff, "staffProfiles/staff-1"), {photo: "x"}));
  await assertFails(setDoc(doc(staff, "staffProfiles/staff-1"), {
    ...photo(10),
    role: "owner",
  }));
  await assertFails(getDoc(doc(other, "staffProfiles/staff-1")));
  await assertFails(setDoc(doc(other, "staffProfiles/staff-1"), photo(10)));
  await assertFails(setDoc(doc(customer, "staffProfiles/customer-1"), photo(10)));
  await assertSucceeds(deleteDoc(doc(staff, "staffProfiles/staff-1")));
});

test("only staff can switch menu items off, and customers can see them", async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "admins/staff-1"), {name: "Kitchen"});
  });
  const staff = testEnv.authenticatedContext("staff-1").firestore();
  const customer = testEnv.authenticatedContext("customer-1", {
    phone_number: "+923001234567",
  }).firestore();
  const anonymous = testEnv.unauthenticatedContext().firestore();
  const path = "menu/availability";

  await assertSucceeds(setDoc(doc(staff, path), {soldOut: ["cola"]}));
  await assertSucceeds(setDoc(
    doc(staff, path),
    {soldOut: arrayUnion("fries"), updatedAt: serverTimestamp()},
    {merge: true},
  ));
  await assertFails(setDoc(doc(staff, path), {soldOut: "cola"}));
  await assertFails(setDoc(doc(staff, path), {soldOut: [], prices: {cola: 0}}));
  await assertFails(setDoc(doc(staff, "menu/prices"), {soldOut: []}));
  await assertFails(deleteDoc(doc(staff, path)));

  await assertSucceeds(getDoc(doc(customer, path)));
  await assertFails(setDoc(doc(customer, path), {soldOut: []}));
  await assertFails(getDoc(doc(anonymous, path)));
});

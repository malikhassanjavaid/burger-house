"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const {HttpsError} = require("firebase-functions/v2/https");
const {handleHttpRequest} = require("./http_adapter");
const {verifiedCustomerUid} = require("./auth_policy");

function fakeResponse() {
  return {
    statusCode: 0,
    body: undefined,
    headers: {},
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(body) {
      this.body = body;
      return this;
    },
    setHeader(name, value) {
      this.headers[name] = value;
    },
    end() {
      this.ended = true;
      return this;
    },
  };
}

const handlers = {
  echo: async (request) => ({
    uid: verifiedCustomerUid(request),
    data: request.data,
  }),
  fail: async () => {
    throw new HttpsError("failed-precondition", "Nope.");
  },
  crash: async () => {
    throw new Error("secret internals");
  },
};

const verifyIdToken = async (token) => {
  if (token !== "good-token") throw new Error("bad token");
  return {uid: "customer-1", phone_number: "+923001234567"};
};

async function call(name, {method = "POST", token, body} = {}) {
  const res = fakeResponse();
  await handleHttpRequest(
    {
      method,
      query: {name},
      headers: token ? {authorization: `Bearer ${token}`} : {},
      body,
    },
    res,
    {name, handlers, verifyIdToken},
  );
  return res;
}

test("verified requests reach the handler with callable-style auth", async () => {
  const res = await call("echo", {token: "good-token", body: {data: {a: 1}}});
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, {result: {uid: "customer-1", data: {a: 1}}});
});

test("accepts a JSON string body", async () => {
  const res = await call("echo", {token: "good-token", body: "{\"data\":{\"b\":2}}"});
  assert.deepEqual(res.body.result.data, {b: 2});
});

test("rejects bad tokens and signed-out requests", async () => {
  const bad = await call("echo", {token: "forged", body: {data: {}}});
  assert.equal(bad.statusCode, 401);
  assert.equal(bad.body.error.status, "UNAUTHENTICATED");

  const signedOut = await call("echo", {body: {data: {}}});
  assert.equal(signedOut.statusCode, 401);
  assert.equal(signedOut.body.error.status, "UNAUTHENTICATED");
});

test("returns callable error codes and hides unexpected errors", async () => {
  const fail = await call("fail", {token: "good-token"});
  assert.equal(fail.statusCode, 400);
  assert.deepEqual(fail.body, {error: {status: "FAILED_PRECONDITION", message: "Nope."}});

  const crash = await call("crash", {token: "good-token"});
  assert.equal(crash.statusCode, 500);
  assert.equal(crash.body.error.status, "INTERNAL");
  assert.doesNotMatch(crash.body.error.message, /secret/);
});

test("browsers may call the API from the dashboard", async () => {
  const preflight = await call("echo", {method: "OPTIONS"});
  assert.equal(preflight.statusCode, 204);
  assert.equal(preflight.ended, true);
  assert.equal(preflight.headers["Access-Control-Allow-Origin"], "*");
  assert.match(preflight.headers["Access-Control-Allow-Headers"], /Authorization/);

  const post = await call("echo", {token: "good-token", body: {data: {}}});
  assert.equal(post.headers["Access-Control-Allow-Origin"], "*");
});

test("only POST to known endpoints is allowed", async () => {
  assert.equal((await call("echo", {method: "GET"})).statusCode, 405);
  assert.equal((await call("toString", {token: "good-token"})).statusCode, 404);
  assert.equal((await call("nothing", {token: "good-token"})).statusCode, 404);
});

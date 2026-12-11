"use strict";

/**
 * Serves the shared handlers over plain HTTPS (used on Vercel).
 *
 * It speaks the same wire format as Firebase callable functions:
 *   request:  POST {"data": {...}} with "Authorization: Bearer <ID token>"
 *   success:  200 {"result": {...}}
 *   failure:  4xx/5xx {"error": {"status": "INVALID_ARGUMENT", "message": "..."}}
 * so the app can talk to either host with the same client code.
 */

const {HttpsError} = require("firebase-functions/v2/https");

function sendError(res, status, canonicalName, message) {
  res.status(status).json({error: {status: canonicalName, message}});
}

function parseBody(body) {
  if (body === undefined || body === null || body === "") return {};
  if (typeof body === "string") return JSON.parse(body);
  if (Buffer.isBuffer(body)) return JSON.parse(body.toString("utf8"));
  return body;
}

/**
 * @param {object} req Node/Vercel request ({method, query, headers, body}).
 * @param {object} res Vercel response (status().json()).
 * @param {object} options
 * @param {string} options.name Endpoint name from the URL.
 * @param {object} options.handlers From createHandlers().
 * @param {(token: string) => Promise<object>} options.verifyIdToken
 *   Verifies a Firebase ID token and returns its decoded claims.
 */
async function handleHttpRequest(req, res, {name, handlers, verifyIdToken}) {
  // The manager dashboard runs in a browser on another domain. Requests are
  // authorised by the Firebase ID token header (never cookies), so any
  // origin may call the API.
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "POST, OPTIONS");
  res.setHeader("Access-Control-Allow-Headers", "Authorization, Content-Type");
  res.setHeader("Access-Control-Max-Age", "86400");
  if (req.method === "OPTIONS") {
    return res.status(204).end();
  }

  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return sendError(res, 405, "INVALID_ARGUMENT", "Use POST.");
  }
  if (!Object.prototype.hasOwnProperty.call(handlers, name)) {
    return sendError(res, 404, "NOT_FOUND", "Unknown endpoint.");
  }

  let body;
  try {
    body = parseBody(req.body);
  } catch (_) {
    return sendError(res, 400, "INVALID_ARGUMENT", "The request body is not valid JSON.");
  }

  let auth;
  const header = String(req.headers.authorization || "");
  const match = header.match(/^Bearer (.+)$/);
  if (match) {
    try {
      const token = await verifyIdToken(match[1]);
      auth = {uid: token.uid, token};
    } catch (_) {
      return sendError(
        res,
        401,
        "UNAUTHENTICATED",
        "Your sign-in session expired. Please sign in again and retry.",
      );
    }
  }

  try {
    const result = await handlers[name]({auth, data: body.data || {}});
    return res.status(200).json({result: result === undefined ? null : result});
  } catch (error) {
    if (error instanceof HttpsError) {
      const {canonicalName, status} = error.httpErrorCode;
      return sendError(res, status, canonicalName, error.message);
    }
    console.error(`Unhandled error in ${name}`, error);
    return sendError(res, 500, "INTERNAL", "Something went wrong. Please try again.");
  }
}

module.exports = {handleHttpRequest};

import { createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { isEmulator, requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";
import { enqueueInAppNotification } from "./orders";

const IssueTokenSchema = z.object({
  requestId: z.string().uuid(),
  resourceType: z.enum(["ORDER"]),
  resourceId: z.string().trim().min(2).max(120),
});

const ConfirmPickupSchema = z.object({
  requestId: z.string().uuid(),
  resourceType: z.enum(["ORDER"]),
  resourceId: z.string().trim().min(2).max(120),
  token: z.string().trim().min(6).max(128),
  cashConfirmed: z.boolean().optional(),
  expectedVersion: z.number().int().positive().optional(),
});

function getPickupSecret(): string {
  const configured = process.env.PICKUP_TOKEN_SECRET;
  if (configured && configured.length >= 16) return configured;
  if (isEmulator()) return "demo-khanashare-pickup-hmac-secret";
  throw new Error("PICKUP_TOKEN_SECRET must be configured in production.");
}

export function hashPickupCode(raw: string, resourceKey: string): string {
  return createHmac("sha256", getPickupSecret())
    .update(`${resourceKey}:${raw}`)
    .digest("hex");
}

export function verifyHashConstantTime(expectedHex: string, candidateHex: string): boolean {
  const a = Buffer.from(expectedHex, "hex");
  const b = Buffer.from(candidateHex, "hex");
  if (a.length !== b.length) return false;
  return timingSafeEqual(a, b);
}

/** Formats Asia/Karachi `YYYY-MM-DD` dayKey (§13). */
export function karachiDayKey(ts: Timestamp): string {
  const pktMs = ts.toMillis() + 5 * 3600_000;
  return new Date(pktMs).toISOString().slice(0, 10);
}

export const issuePickupToken = onCall(
  { enforceAppCheck: shouldEnforceAppCheck(), secrets: isEmulator() ? [] : ["PICKUP_TOKEN_SECRET"] },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = IssueTokenSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();
    const secretKey = `${input.resourceType}_${input.resourceId}`;

    const rawToken = randomBytes(16).toString("base64url");
    const fallbackCode = randomBytes(4).toString("hex").toUpperCase();
    const verifierHash = hashPickupCode(rawToken, secretKey);
    const fallbackHash = hashPickupCode(fallbackCode, secretKey);

    const txRes = await db.runTransaction(async (tx) => {
      await requireActiveUser(tx, auth.uid);

      const orderSnap = await tx.get(db.collection("orders").doc(input.resourceId));
      if (!orderSnap.exists) fail("not-found", "NOT_FOUND", "Order not found.");
      const order = orderSnap.data()!;
      if (order.buyerUid !== auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Only the buyer can request this pickup token.");
      }
      if (!["RESERVED", "READY"].includes(order.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Order is not active for pickup.");
      }

      const listingSnap = await tx.get(db.collection("listings").doc(order.listingId as string));
      if (!listingSnap.exists || listingSnap.data()?.safety?.recalled === true) {
        fail("failed-precondition", "UNSAFE", "Listing was recalled or quarantined.");
      }

      const now = Timestamp.now();
      if ((order.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Pickup deadline has passed.");
      }

      const secretRef = db.collection("pickupSecrets").doc(secretKey);
      const existingSecret = await tx.get(secretRef);
      const nextGen = existingSecret.exists
        ? ((existingSecret.data()?.generation as number | undefined) ?? 0) + 1
        : 1;

      const expiresAt = Timestamp.fromMillis(now.toMillis() + 10 * 60_000);
      tx.set(secretRef, {
        verifierHash,
        fallbackHash,
        generation: nextGen,
        expiresAt,
        failedAttempts: 0,
        consumedAt: null,
        issuedToUid: auth.uid,
        updatedAt: now,
      });

      return { generation: nextGen, expiresAt: expiresAt.toDate().toISOString() };
    });

    return {
      resourceId: input.resourceId,
      status: "ISSUED",
      version: txRes.generation,
      serverTime: serverNowIso(),
      token: rawToken,
      fallbackCode,
      expiresAt: txRes.expiresAt,
    };
  },
);

export const confirmPickup = onCall(
  { enforceAppCheck: shouldEnforceAppCheck(), secrets: isEmulator() ? [] : ["PICKUP_TOKEN_SECRET"] },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ConfirmPickupSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();
    const secretKey = `${input.resourceType}_${input.resourceId}`;

    const candidateHash = hashPickupCode(input.token.trim(), secretKey);
    const candidateUpperHash = hashPickupCode(input.token.trim().toUpperCase(), secretKey);

    const result = await runIdempotent(auth.uid, "confirmPickup", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);

      const orderRef = db.collection("orders").doc(input.resourceId);
      const orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists) fail("not-found", "NOT_FOUND", "Order not found.");
      const order = orderSnap.data()!;

      const memSnap = await tx.get(
        db.collection("memberships").doc(`${order.orgId}_${auth.uid}`),
      );
      if (!memSnap.exists || memSnap.data()?.active !== true) {
        fail("permission-denied", "FORBIDDEN", "Scanner is not authorized for this organization.");
      }

      if (input.expectedVersion !== undefined && (order.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Order changed concurrently.");
      }
      if (!["RESERVED", "READY"].includes(order.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Order is already collected or canceled.");
      }
      if (input.cashConfirmed !== true) {
        fail("invalid-argument", "INVALID_INPUT", "Confirm cash received on pickup before completing.");
      }

      const listingRef = db.collection("listings").doc(order.listingId as string);
      const listingSnap = await tx.get(listingRef);
      if (!listingSnap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = listingSnap.data()!;
      if (listing.safety?.recalled === true || listing.status === "QUARANTINED") {
        fail("failed-precondition", "UNSAFE", "Listing is quarantined or recalled; handover blocked.");
      }

      const now = Timestamp.now();
      if ((order.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Pickup window has expired.");
      }

      const secretRef = db.collection("pickupSecrets").doc(secretKey);
      const secretSnap = await tx.get(secretRef);
      if (!secretSnap.exists) {
        fail("failed-precondition", "INVALID_STATE", "No active pickup token issued.");
      }
      const secret = secretSnap.data()!;
      if (secret.consumedAt !== null) {
        fail("failed-precondition", "INVALID_STATE", "Pickup token already used.");
      }
      if ((secret.expiresAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Pickup token expired. Ask buyer to refresh QR.");
      }
      if (((secret.failedAttempts as number | undefined) ?? 0) >= 5) {
        fail("resource-exhausted", "TOO_MANY_ATTEMPTS", "Too many invalid pickup attempts.");
      }

      const matchesPrimary = verifyHashConstantTime(secret.verifierHash as string, candidateHash);
      const matchesFallback = verifyHashConstantTime(secret.fallbackHash as string, candidateUpperHash);
      if (!matchesPrimary && !matchesFallback) {
        // Throwing inside the transaction would roll back the counter.
        tx.update(secretRef, { failedAttempts: FieldValue.increment(1), updatedAt: now });
        return { status: "INVALID_CODE", resourceId: orderRef.id };
      }

      const nextOrderVersion = (order.version as number) + 1;
      const qty = order.qty as number;
      const savingsPaisa =
        ((order.referencePricePaisa as number) - (order.unitPricePaisa as number)) * qty;
      const dayKey = karachiDayKey(now);

      tx.update(secretRef, { consumedAt: now, updatedAt: now });
      tx.update(orderRef, {
        status: "COLLECTED",
        paymentStatus: "CASH_RECORDED",
        collectedAt: now,
        updatedAt: now,
        version: nextOrderVersion,
      });
      tx.update(listingRef, {
        reservedQty: Math.max(0, (listing.reservedQty as number) - qty),
        collectedQty: (listing.collectedQty as number) + qty,
        version: (listing.version as number) + 1,
        updatedAt: now,
      });

      const orgMetricRef = db.collection("metricsDaily").doc(`org_${order.orgId}_${dayKey}`);
      tx.set(
        orgMetricRef,
        {
          scopeType: "ORG",
          scopeId: order.orgId,
          dayKey,
          completedOrders: FieldValue.increment(1),
          collectedPortions: FieldValue.increment(qty),
          savingsPaisa: FieldValue.increment(Math.max(0, savingsPaisa)),
          reconciledAt: now,
          schemaVersion: SCHEMA_VERSION,
        },
        { merge: true },
      );

      enqueueInAppNotification(tx, {
        uid: order.buyerUid as string,
        type: "ORDER_COLLECTED",
        localizationKey: "notif_order_collected",
        resourceId: orderRef.id,
        safePayload: { title: order.itemSnapshot?.title ?? "Order", totalPaisa: order.totalPaisa },
      });

      return {
        resourceId: orderRef.id,
        status: "COLLECTED",
        version: nextOrderVersion,
        serverTime: serverNowIso(),
        paymentStatus: "CASH_RECORDED",
      };
    });
    if (result.status === "INVALID_CODE") {
      fail("permission-denied", "FORBIDDEN", "Invalid pickup code.");
    }
    return result;
  },
);

import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";

const ReserveOrderSchema = z.object({
  requestId: z.string().uuid(),
  listingId: z.string().trim().min(2).max(120),
  qty: z.number().int().positive().max(20),
  expectedVersion: z.number().int().positive(),
  expectedPricePaisa: z.number().int().positive(),
});

const OrderActionSchema = z.object({
  requestId: z.string().uuid(),
  orderId: z.string().trim().min(2).max(120),
  expectedVersion: z.number().int().positive(),
});

const CancelOrderSchema = z.object({
  requestId: z.string().uuid(),
  orderId: z.string().trim().min(2).max(120),
  reason: z.string().trim().min(3).max(300),
  expectedVersion: z.number().int().positive(),
});

export function enqueueInAppNotification(
  tx: FirebaseFirestore.Transaction,
  params: {
    uid: string;
    type: string;
    localizationKey: string;
    resourceId: string;
    safePayload: Record<string, unknown>;
  },
): void {
  const db = getFirestore();
  const now = Timestamp.now();
  const notifRef = db.collection("notifications").doc(params.uid).collection("items").doc();
  tx.set(notifRef, {
    type: params.type,
    localizationKey: params.localizationKey,
    safePayload: params.safePayload,
    resourceId: params.resourceId,
    readAt: null,
    createdAt: now,
  });

  const outboxRef = db.collection("outbox").doc(`${params.type}_${params.resourceId}_${params.uid}`);
  tx.set(outboxRef, {
    eventId: outboxRef.id,
    eventType: params.type,
    recipientUid: params.uid,
    resourceId: params.resourceId,
    status: "PENDING",
    attempts: 0,
    createdAt: now,
    nextAttemptAt: now,
  });
}

export const reserveOrder = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ReserveOrderSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid reservation.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "reserveOrder", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);

      const listingRef = db.collection("listings").doc(input.listingId);
      const listingSnap = await tx.get(listingRef);
      if (!listingSnap.exists) {
        fail("not-found", "NOT_FOUND", "Listing not found.");
      }
      const listing = listingSnap.data()!;

      const orgRef = db.collection("organizations").doc(listing.orgId as string);
      const policyCfgSnap = await tx.get(db.collection("config").doc("activePolicy"));
      const orgSnap = await tx.get(orgRef);

      if (!orgSnap.exists || orgSnap.data()?.status !== "ACTIVE") {
        fail("failed-precondition", "INVALID_STATE", "Seller organization is not active.");
      }
      const org = orgSnap.data()!;

      const policyId = policyCfgSnap.data()?.policyVersionId as string | undefined;
      if (!policyId) {
        fail("failed-precondition", "INVALID_STATE", "Safety policy not configured.");
      }
      const policySnap = await tx.get(db.collection("policies").doc(policyId));
      const maxPerOrder = (policySnap.data()?.maxUnitsPerOrder as number | undefined) ?? 5;
      if (input.qty > maxPerOrder) {
        fail("invalid-argument", "INVALID_INPUT", `Maximum ${maxPerOrder} units allowed per order.`);
      }

      if (listing.safety?.recalled === true || listing.status === "QUARANTINED") {
        fail("failed-precondition", "UNSAFE", "Listing is quarantined or recalled.");
      }
      if (listing.status !== "ACTIVE") {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Listing is no longer available.");
      }

      const now = Timestamp.now();
      const cutoff = listing.effectiveCutoffAt as Timestamp;
      const pickupEnd = listing.pickupEndAt as Timestamp;
      if (cutoff.toMillis() <= now.toMillis() || pickupEnd.toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Pickup window or safety cutoff has expired.");
      }

      const currentVersion = listing.version as number;
      const currentSalePrice = listing.priceSalePaisa as number;
      if (currentVersion !== input.expectedVersion || currentSalePrice !== input.expectedPricePaisa) {
        fail(
          "aborted",
          "PRICE_CHANGED",
          "Listing price or availability changed. Please review and confirm again.",
        );
      }

      const available = listing.availableQty as number;
      const reserved = listing.reservedQty as number;
      if (available < input.qty) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Not enough stock remaining.");
      }

      const nextAvailable = available - input.qty;
      const nextReserved = reserved + input.qty;
      const nextListingVersion = currentVersion + 1;
      const nextListingStatus = nextAvailable === 0 ? "SOLD_OUT" : "ACTIVE";
      const totalPaisa = currentSalePrice * input.qty;

      const orderRef = db.collection("orders").doc();
      const publicRef = db.collection("publicListings").doc(listingRef.id);

      tx.update(listingRef, {
        availableQty: nextAvailable,
        reservedQty: nextReserved,
        status: nextListingStatus,
        version: nextListingVersion,
        updatedAt: now,
      });

      if (nextAvailable === 0) {
        tx.delete(publicRef);
      } else {
        tx.update(publicRef, {
          availableQty: nextAvailable,
          version: nextListingVersion,
          updatedAt: now,
        });
      }

      tx.set(orderRef, {
        buyerUid: auth.uid,
        orgId: listing.orgId,
        listingId: listingRef.id,
        batchId: listing.batchId,
        qty: input.qty,
        status: "RESERVED",
        unitPricePaisa: currentSalePrice,
        referencePricePaisa: listing.priceOriginalPaisa,
        totalPaisa,
        paymentMethod: "CASH_ON_PICKUP",
        paymentStatus: "UNPAID",
        listingVersion: nextListingVersion,
        itemSnapshot: {
          title: listing.title,
          unitLabel: listing.unitLabel,
          orgName: org.displayName,
          storageType: listing.safety?.storageType ?? "AMBIENT",
          allergenStatus: listing.safety?.allergenStatus ?? "UNKNOWN",
          allergenList: listing.safety?.allergenList ?? [],
        },
        pickupStartAt: listing.pickupStartAt,
        pickupEndAt: listing.pickupEndAt,
        effectiveCutoffAt: listing.effectiveCutoffAt,
        cancelCutoffAt: listing.pickupStartAt,
        statusReason: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
        collectedAt: null,
        schemaVersion: SCHEMA_VERSION,
      });

      enqueueInAppNotification(tx, {
        uid: auth.uid,
        type: "ORDER_CONFIRMED",
        localizationKey: "notif_order_confirmed",
        resourceId: orderRef.id,
        safePayload: { title: listing.title, qty: input.qty, totalPaisa },
      });

      if (org.ownerUid) {
        enqueueInAppNotification(tx, {
          uid: org.ownerUid as string,
          type: "NEW_ORDER_RECEIVED",
          localizationKey: "notif_new_order",
          resourceId: orderRef.id,
          safePayload: { title: listing.title, qty: input.qty },
        });
      }

      return {
        resourceId: orderRef.id,
        status: "RESERVED",
        version: 1,
        serverTime: serverNowIso(),
        orderId: orderRef.id,
        totalPaisa,
      };
    });
  },
);

export const markReady = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = OrderActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "markReady", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const orderRef = db.collection("orders").doc(input.orderId);
      const orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists) fail("not-found", "NOT_FOUND", "Order not found.");
      const order = orderSnap.data()!;

      const memSnap = await tx.get(
        db.collection("memberships").doc(`${order.orgId}_${auth.uid}`),
      );
      if (!memSnap.exists || memSnap.data()?.active !== true) {
        fail("permission-denied", "FORBIDDEN", "Not an active member of seller organization.");
      }
      if ((order.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Order changed concurrently.");
      }
      if (order.status !== "RESERVED") {
        fail("failed-precondition", "INVALID_STATE", "Only RESERVED orders can be marked ready.");
      }

      const now = Timestamp.now();
      if ((order.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Order pickup cutoff has expired.");
      }

      const nextVersion = (order.version as number) + 1;
      tx.update(orderRef, { status: "READY", version: nextVersion, updatedAt: now });

      enqueueInAppNotification(tx, {
        uid: order.buyerUid as string,
        type: "ORDER_READY",
        localizationKey: "notif_order_ready",
        resourceId: orderRef.id,
        safePayload: { title: order.itemSnapshot?.title ?? "Order" },
      });

      return {
        resourceId: orderRef.id,
        status: "READY",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const cancelOrder = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = CancelOrderSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "cancelOrder", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const orderRef = db.collection("orders").doc(input.orderId);
      const orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists) fail("not-found", "NOT_FOUND", "Order not found.");
      const order = orderSnap.data()!;

      if ((order.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Order changed concurrently.");
      }
      if (!["RESERVED", "READY"].includes(order.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Order cannot be canceled in current state.");
      }

      const isBuyer = order.buyerUid === auth.uid;
      const memSnap = await tx.get(
        db.collection("memberships").doc(`${order.orgId}_${auth.uid}`),
      );
      const isSeller = memSnap.exists && memSnap.data()?.active === true;
      let isAdminUser = false;
      if (!isBuyer && !isSeller && auth.token.admin === true) {
        await requireAdmin(tx, auth, "OPERATIONS");
        isAdminUser = true;
      }

      if (!isBuyer && !isSeller && !isAdminUser) {
        fail("permission-denied", "FORBIDDEN", "Not authorized to cancel this order.");
      }

      const now = Timestamp.now();
      if (isBuyer && !isSeller && !isAdminUser) {
        const cancelCutoff = order.cancelCutoffAt as Timestamp;
        if (now.toMillis() > cancelCutoff.toMillis()) {
          fail("failed-precondition", "EXPIRED", "Buyer cancellation window has closed.");
        }
      }

      const listingRef = db.collection("listings").doc(order.listingId as string);
      const listingSnap = await tx.get(listingRef);
      const orgSnap = await tx.get(db.collection("organizations").doc(order.orgId as string));
      const nextOrderStatus = isBuyer && !isSeller && !isAdminUser ? "CANCELED_BY_BUYER" : "CANCELED_BY_SELLER";
      const nextOrderVersion = (order.version as number) + 1;

      tx.update(orderRef, {
        status: nextOrderStatus,
        statusReason: input.reason,
        version: nextOrderVersion,
        updatedAt: now,
      });

      if (listingSnap.exists) {
        const listing = listingSnap.data()!;
        const qty = order.qty as number;
        const canRestock =
          listing.safety?.recalled !== true &&
          !["QUARANTINED", "EXPIRED", "REMOVED"].includes(listing.status as string) &&
          (listing.effectiveCutoffAt as Timestamp).toMillis() > now.toMillis();

        const nextReserved = Math.max(0, (listing.reservedQty as number) - qty);
        const nextAvailable = canRestock
          ? (listing.availableQty as number) + qty
          : (listing.availableQty as number);
        const nextWithdrawn = canRestock
          ? (listing.withdrawnQty as number)
          : (listing.withdrawnQty as number) + qty;
        const nextListingVersion = (listing.version as number) + 1;
        const nextListingStatus =
          canRestock && listing.status === "SOLD_OUT" && nextAvailable > 0
            ? "ACTIVE"
            : (listing.status as string);

        tx.update(listingRef, {
          reservedQty: nextReserved,
          availableQty: nextAvailable,
          withdrawnQty: nextWithdrawn,
          status: nextListingStatus,
          version: nextListingVersion,
          updatedAt: now,
        });

        const publicRef = db.collection("publicListings").doc(listingRef.id);
        if (nextListingStatus === "ACTIVE" && nextAvailable > 0 && orgSnap.exists) {
          const org = orgSnap.data()!;
          const safety = listing.safety as Record<string, unknown>;
          tx.set(publicRef, {
            listingId: listingRef.id,
            orgId: listing.orgId,
            orgName: org.displayName,
            verificationBadge: "PLATFORM_VERIFIED",
            type: listing.type,
            title: listing.title,
            description: listing.description,
            photoRefs: listing.photoRefs ?? [],
            unitLabel: listing.unitLabel,
            packWeightGrams: listing.packWeightGrams ?? null,
            availableQty: nextAvailable,
            priceOriginalPaisa: listing.priceOriginalPaisa,
            priceSalePaisa: listing.priceSalePaisa,
            pickupStartAt: listing.pickupStartAt,
            pickupEndAt: listing.pickupEndAt,
            effectiveCutoffAt: listing.effectiveCutoffAt,
            markedDateType: safety.markedDateType ?? null,
            markedDateRaw: safety.markedDateRaw ?? null,
            produceCondition: safety.produceCondition ?? null,
            allergenStatus: safety.allergenStatus ?? "UNKNOWN",
            allergenList: safety.allergenList ?? [],
            storageType: safety.storageType ?? "AMBIENT",
            storageDeclaration: safety.storageDeclaration ?? "",
            cityId: listing.cityId,
            areaId: listing.areaId,
            status: "ACTIVE",
            version: nextListingVersion,
            updatedAt: now,
          });
        }
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: nextOrderStatus,
        entityType: "order",
        entityId: orderRef.id,
        safeBefore: { status: order.status },
        safeAfter: { status: nextOrderStatus },
        reason: input.reason,
        requestId: input.requestId,
      });

      enqueueInAppNotification(tx, {
        uid: order.buyerUid as string,
        type: "ORDER_CANCELED",
        localizationKey: "notif_order_canceled",
        resourceId: orderRef.id,
        safePayload: { reason: input.reason },
      });

      return {
        resourceId: orderRef.id,
        status: nextOrderStatus,
        version: nextOrderVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { enqueueInAppNotification } from "../orders/orders";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";

const AdminModerateSchema = z.object({
  requestId: z.string().uuid(),
  entityType: z.enum(["ORGANIZATION", "LISTING", "DONATION", "USER"]),
  id: z.string().trim().min(2).max(120),
  action: z.enum(["SUSPEND", "RESTORE", "QUARANTINE", "REMOVE", "REACTIVATE"]),
  reason: z.string().trim().min(3).max(500),
  expectedVersion: z.number().int().positive().optional(),
});

const SubmitReportSchema = z.object({
  requestId: z.string().uuid(),
  resourceType: z.enum(["ORDER", "LISTING", "DONATION", "ALLOCATION"]),
  resourceId: z.string().trim().min(2).max(120),
  category: z.enum([
    "FOOD_SAFETY",
    "FALSE_LISTING",
    "NON_COLLECTION",
    "MISCONDUCT",
    "CASH_DISPUTE",
  ]),
  description: z.string().trim().min(5).max(800),
  evidenceIds: z.array(z.string().trim().min(2).max(120)).max(5).default([]),
});

const ResolveReportSchema = z.object({
  requestId: z.string().uuid(),
  reportId: z.string().trim().min(2).max(120),
  resolution: z.string().trim().min(3).max(500),
  expectedVersion: z.number().int().positive(),
});

const SubmitReviewSchema = z.object({
  requestId: z.string().uuid(),
  orderId: z.string().trim().min(2).max(120),
  rating: z.number().int().min(1).max(5),
  text: z.string().trim().max(500).default(""),
});

export const adminModerate = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = AdminModerateSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid moderation.");
    }
    const input = parsed.data;
    const db = getFirestore();

    const result = await runIdempotent(auth.uid, "adminModerate", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "MODERATOR");
      const now = Timestamp.now();

      if (input.entityType === "ORGANIZATION") {
        const orgRef = db.collection("organizations").doc(input.id);
        const snap = await tx.get(orgRef);
        if (!snap.exists) fail("not-found", "NOT_FOUND", "Organization not found.");
        const org = snap.data()!;
        if (input.expectedVersion !== undefined && org.version !== input.expectedVersion) {
          fail("aborted", "CONFLICT", "Organization changed concurrently.");
        }
        const suspend = input.action === "SUSPEND";
        const nextStatus = suspend ? "SUSPENDED" : "ACTIVE";
        const nextVersion = ((org.version as number | undefined) ?? 1) + 1;
        tx.update(orgRef, { status: nextStatus, version: nextVersion, updatedAt: now });
        tx.set(
          db.collection("publicOrganizations").doc(input.id),
          { active: !suspend, updatedAt: now },
          { merge: true },
        );
        appendAuditLog(tx, {
          actorUid: auth.uid,
          action: suspend ? "ORG_SUSPENDED" : "ORG_RESTORED",
          entityType: "organization",
          entityId: input.id,
          safeBefore: { status: org.status },
          safeAfter: { status: nextStatus },
          reason: input.reason,
          requestId: input.requestId,
        });
        return {
          resourceId: input.id,
          status: nextStatus,
          version: nextVersion,
          serverTime: serverNowIso(),
          followUp: suspend ? "SUSPEND_ORG_LISTINGS" : null,
        };
      }

      if (input.entityType === "LISTING") {
        const ref = db.collection("listings").doc(input.id);
        const snap = await tx.get(ref);
        if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
        const l = snap.data()!;
        const isQuarantine = input.action === "QUARANTINE";
        const nextStatus = isQuarantine ? "QUARANTINED" : "REMOVED";
        const nextVersion = ((l.version as number | undefined) ?? 1) + 1;

        // Quarantine source first so all future reservations/handovers fail immediately (AT-17)
        tx.update(ref, {
          status: nextStatus,
          "safety.recalled": isQuarantine,
          "safety.quarantineReason": input.reason,
          version: nextVersion,
          updatedAt: now,
        });
        tx.delete(db.collection("publicListings").doc(input.id));

        appendAuditLog(tx, {
          actorUid: auth.uid,
          action: `LISTING_${nextStatus}`,
          entityType: "listing",
          entityId: input.id,
          safeBefore: { status: l.status },
          safeAfter: { status: nextStatus },
          reason: input.reason,
          requestId: input.requestId,
        });
        return {
          resourceId: input.id,
          status: nextStatus,
          version: nextVersion,
          serverTime: serverNowIso(),
          followUp: isQuarantine ? "RECONCILE_LISTING_ORDERS" : null,
        };
      }

      if (input.entityType === "DONATION") {
        const ref = db.collection("donations").doc(input.id);
        const snap = await tx.get(ref);
        if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
        const d = snap.data()!;
        const nextVersion = ((d.version as number | undefined) ?? 1) + 1;
        tx.update(ref, {
          status: "QUARANTINED",
          userFacingReason: input.reason,
          version: nextVersion,
          updatedAt: now,
        });
        tx.delete(db.collection("publicDonations").doc(input.id));
        appendAuditLog(tx, {
          actorUid: auth.uid,
          action: "DONATION_QUARANTINED",
          entityType: "donation",
          entityId: input.id,
          safeBefore: { status: d.status },
          safeAfter: { status: "QUARANTINED" },
          reason: input.reason,
          requestId: input.requestId,
        });
        return {
          resourceId: input.id,
          status: "QUARANTINED",
          version: nextVersion,
          serverTime: serverNowIso(),
          followUp: null,
        };
      }

      // USER
      const uRef = db.collection("users").doc(input.id);
      const uSnap = await tx.get(uRef);
      if (!uSnap.exists) fail("not-found", "NOT_FOUND", "User not found.");
      const u = uSnap.data()!;
      const nextStatus = input.action === "SUSPEND" ? "SUSPENDED" : "ACTIVE";
      const nextVersion = ((u.version as number | undefined) ?? 1) + 1;
      tx.update(uRef, { status: nextStatus, version: nextVersion, updatedAt: now });
      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: `USER_${nextStatus}`,
        entityType: "user",
        entityId: input.id,
        safeBefore: { status: u.status },
        safeAfter: { status: nextStatus },
        reason: input.reason,
        requestId: input.requestId,
      });
      return {
        resourceId: input.id,
        status: nextStatus,
        version: nextVersion,
        serverTime: serverNowIso(),
        followUp: null,
      };
    });

    // Post-commit asynchronous reconciliation for suspended orgs or quarantined listings (AT-04, AT-17)
    if (result.followUp === "SUSPEND_ORG_LISTINGS") {
      const activeListings = await db
        .collection("listings")
        .where("orgId", "==", input.id)
        .where("status", "==", "ACTIVE")
        .limit(50)
        .get();
      const batch = db.batch();
      const now = Timestamp.now();
      for (const doc of activeListings.docs) {
        batch.update(doc.ref, {
          status: "PAUSED",
          version: ((doc.data().version as number | undefined) ?? 1) + 1,
          updatedAt: now,
        });
        batch.delete(db.collection("publicListings").doc(doc.id));
      }
      await batch.commit();
    } else if (result.followUp === "RECONCILE_LISTING_ORDERS") {
      const activeOrders = await db
        .collection("orders")
        .where("listingId", "==", input.id)
        .where("status", "in", ["RESERVED", "READY"])
        .limit(50)
        .get();
      const now = Timestamp.now();
      for (const ordDoc of activeOrders.docs) {
        await db.runTransaction(async (tx) => {
          const fresh = await tx.get(ordDoc.ref);
          if (!fresh.exists || !["RESERVED", "READY"].includes(fresh.data()?.status as string)) {
            return;
          }
          const o = fresh.data()!;
          tx.update(ordDoc.ref, {
            status: "CANCELED_SAFETY",
            statusReason: input.reason,
            version: ((o.version as number | undefined) ?? 1) + 1,
            updatedAt: now,
          });
          enqueueInAppNotification(tx, {
            uid: o.buyerUid as string,
            type: "SAFETY_RECALL",
            localizationKey: "notif_safety_recall",
            resourceId: ordDoc.id,
            safePayload: { reason: input.reason, title: o.itemSnapshot?.title ?? "Order" },
          });
        });
      }
    }

    return result;
  },
);

export const submitReport = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SubmitReportSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid report.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "submitReport", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const now = Timestamp.now();
      const reportRef = db.collection("reports").doc();

      tx.set(reportRef, {
        reporterUid: auth.uid,
        resourceType: input.resourceType,
        resourceId: input.resourceId,
        category: input.category,
        description: input.description,
        evidenceIds: input.evidenceIds,
        status: "OPEN",
        assignedAdmin: null,
        userFacingResolution: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "REPORT_SUBMITTED",
        entityType: "report",
        entityId: reportRef.id,
        safeAfter: { category: input.category, resourceType: input.resourceType, resourceId: input.resourceId },
        reason: "User submitted safety/conduct report",
        requestId: input.requestId,
      });

      return {
        resourceId: reportRef.id,
        status: "OPEN",
        version: 1,
        serverTime: serverNowIso(),
        reportId: reportRef.id,
      };
    });
  },
);

export const resolveReport = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ResolveReportSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid resolution.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "resolveReport", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "MODERATOR");

      const ref = db.collection("reports").doc(input.reportId);
      const snap = await tx.get(ref);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Report not found.");
      const r = snap.data()!;
      if ((r.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Report changed concurrently.");
      }

      const nextVersion = (r.version as number) + 1;
      tx.update(ref, {
        status: "RESOLVED",
        assignedAdmin: auth.uid,
        userFacingResolution: input.resolution,
        version: nextVersion,
        updatedAt: Timestamp.now(),
      });

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "REPORT_RESOLVED",
        entityType: "report",
        entityId: ref.id,
        safeBefore: { status: r.status },
        safeAfter: { status: "RESOLVED" },
        reason: input.resolution,
        requestId: input.requestId,
      });

      enqueueInAppNotification(tx, {
        uid: r.reporterUid as string,
        type: "REPORT_RESOLVED",
        localizationKey: "notif_report_resolved",
        resourceId: ref.id,
        safePayload: { resolution: input.resolution },
      });

      return {
        resourceId: ref.id,
        status: "RESOLVED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const submitReview = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SubmitReviewSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid review.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "submitReview", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const orderSnap = await tx.get(db.collection("orders").doc(input.orderId));
      if (!orderSnap.exists) fail("not-found", "NOT_FOUND", "Order not found.");
      const o = orderSnap.data()!;
      if (o.buyerUid !== auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Only the buyer can review this order.");
      }
      if (o.status !== "COLLECTED") {
        fail("failed-precondition", "INVALID_STATE", "Only collected orders can be reviewed.");
      }

      const now = Timestamp.now();
      const reviewRef = db.collection("reviews").doc(input.orderId);
      tx.set(reviewRef, {
        orderId: input.orderId,
        buyerUid: auth.uid,
        orgId: o.orgId,
        rating: input.rating,
        moderatedText: input.text,
        status: "PUBLISHED",
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      return {
        resourceId: input.orderId,
        status: "PUBLISHED",
        version: 1,
        serverTime: serverNowIso(),
      };
    });
  },
);

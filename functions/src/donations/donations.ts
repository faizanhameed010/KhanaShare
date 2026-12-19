import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { enqueueInAppNotification } from "../orders/orders";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";
import { generateCharityOffersForDonation, syncCharityOffers } from "./matching";

export const DONATION_MODES = ["DIRECT", "CHARITY"] as const;
export const EVENT_TYPES = ["WEDDING", "FAMILY_EVENT", "COMMERCIAL_SURPLUS"] as const;

const CreateDonationSchema = z.object({
  requestId: z.string().uuid(),
  mode: z.enum(DONATION_MODES),
  orgId: z.string().trim().min(2).max(120).optional(),
  eventFields: z.object({
    eventType: z.enum(EVENT_TYPES),
    eventAt: z.string().datetime(),
    cityId: z.string().trim().min(2).max(40),
    areaId: z.string().trim().min(2).max(40),
    privateVenue: z.string().trim().min(5).max(250),
    designatedCollectionPoint: z.string().trim().min(3).max(200),
    contactName: z.string().trim().min(2).max(80),
    crowdPlan: z.string().trim().min(3).max(300).optional(),
  }),
  donationFields: z.object({
    title: z.string().trim().min(3).max(100),
    foodType: z.enum(["PREPARED", "PACKAGED", "PRODUCE"]),
    description: z.string().trim().min(5).max(600),
    estimatedPortions: z.number().int().positive().max(2000),
    maxPerClaim: z.number().int().positive().max(10).default(4),
    pickupStartAt: z.string().datetime(),
    pickupEndAt: z.string().datetime(),
    safeHandoverAt: z.string().datetime(),
    storageType: z.enum(["CHILLED", "FROZEN", "AMBIENT_HOT", "AMBIENT"]),
    storageDeclaration: z.string().trim().min(3).max(200),
    allergenStatus: z.enum(["KNOWN", "UNKNOWN"]).default("UNKNOWN"),
    allergenList: z.array(z.string().trim().min(1).max(40)).max(20).default([]),
    edibleSafeDeclaration: z.literal(true),
  }),
});

const SubmitDonationSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  evidenceIds: z.array(z.string().trim().min(2).max(120)).max(10),
  expectedVersion: z.number().int().positive(),
});

const ReviewDonationSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  decision: z.enum(["APPROVE_SCHEDULE", "REQUEST_CHANGES", "REJECT", "QUARANTINE"]),
  reason: z.string().trim().min(3).max(500),
  expectedVersion: z.number().int().positive(),
});

const ConfirmActualFoodSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  actualPortions: z.number().int().positive().max(2000),
  edibleSafeDeclaration: z.literal(true),
  packagingIntact: z.literal(true),
  expectedVersion: z.number().int().positive(),
});

const DonationVersionActionSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  expectedVersion: z.number().int().positive(),
  reason: z.string().trim().min(3).max(300).optional(),
});

export function buildPublicDonationDoc(
  donationId: string,
  d: Record<string, unknown>,
  now: Timestamp,
): Record<string, unknown> {
  return {
    donationId,
    title: d.title,
    foodType: d.foodType,
    description: d.description,
    cityId: d.cityId,
    areaId: d.areaId,
    designatedCollectionPoint: d.designatedCollectionPoint,
    availableQty: d.availableQty,
    maxPerClaim: d.maxPerClaim,
    pickupStartAt: d.pickupStartAt,
    pickupEndAt: d.pickupEndAt,
    effectiveCutoffAt: d.effectiveCutoffAt,
    storageType: d.storageType,
    allergenStatus: d.allergenStatus,
    allergenList: d.allergenList ?? [],
    status: d.status,
    version: d.version,
    updatedAt: now,
  };
}

export const createDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = CreateDonationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid donation.");
    }
    const input = parsed.data;
    const f = input.donationFields;
    const ev = input.eventFields;

    if (input.mode === "DIRECT" && (!ev.crowdPlan || ev.crowdPlan.length < 3)) {
      fail("invalid-argument", "INVALID_INPUT", "Direct distribution requires a crowd/queue plan.");
    }

    const startMs = Date.parse(f.pickupStartAt);
    const endMs = Date.parse(f.pickupEndAt);
    const safeMs = Date.parse(f.safeHandoverAt);
    const eventMs = Date.parse(ev.eventAt);
    if ([startMs, endMs, safeMs, eventMs].some(Number.isNaN)) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid event or collection timestamp.");
    }
    if (endMs <= startMs || endMs > safeMs) {
      fail("invalid-argument", "UNSAFE", "Collection window must be valid and within safe handover deadline.");
    }

    const db = getFirestore();
    return runIdempotent(auth.uid, "createDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);

      if (input.orgId) {
        const orgSnap = await tx.get(db.collection("organizations").doc(input.orgId));
        const memSnap = await tx.get(db.collection("memberships").doc(`${input.orgId}_${auth.uid}`));
        if (!orgSnap.exists || orgSnap.data()?.status !== "ACTIVE") {
          fail("permission-denied", "FORBIDDEN", "Organization is not active.");
        }
        if (!memSnap.exists || memSnap.data()?.active !== true) {
          fail("permission-denied", "FORBIDDEN", "Caller is not an active organization member.");
        }
      }

      const areaSnap = await tx.get(
        db.collection("cities").doc(ev.cityId).collection("areas").doc(ev.areaId),
      );
      if (!areaSnap.exists || areaSnap.data()?.enabled !== true) {
        fail("invalid-argument", "INVALID_INPUT", "Selected city/area is not active.");
      }

      const now = Timestamp.now();
      if (endMs <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Collection window has already ended.");
      }

      const eventRef = db.collection("events").doc();
      const donationRef = db.collection("donations").doc();
      const effectiveMs = Math.min(endMs, safeMs);

      tx.set(eventRef, {
        ownerUid: auth.uid,
        orgId: input.orgId ?? null,
        eventType: ev.eventType,
        eventAt: Timestamp.fromMillis(eventMs),
        cityId: ev.cityId,
        areaId: ev.areaId,
        privateVenue: ev.privateVenue,
        designatedCollectionPoint: ev.designatedCollectionPoint,
        venuePermissionEvidenceIds: [],
        contact: { name: ev.contactName },
        crowdPlan: ev.crowdPlan ?? null,
        estimatedPortions: f.estimatedPortions,
        status: "DRAFT",
        reviewRevision: 0,
        distributionPlan: input.mode,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      tx.set(donationRef, {
        eventId: eventRef.id,
        donorUid: auth.uid,
        orgId: input.orgId ?? null,
        sourceListingId: null,
        mode: input.mode,
        cityId: ev.cityId,
        areaId: ev.areaId,
        designatedCollectionPoint: ev.designatedCollectionPoint,
        title: f.title,
        description: f.description,
        foodType: f.foodType,
        storageType: f.storageType,
        storageDeclaration: f.storageDeclaration,
        allergenStatus: f.allergenStatus,
        allergenList: f.allergenList,
        status: "DRAFT",
        actualConfirmed: false,
        quantityTotal: f.estimatedPortions,
        availableQty: 0,
        committedQty: 0,
        handedOverQty: 0,
        withdrawnQty: 0,
        maxPerClaim: f.maxPerClaim,
        pickupStartAt: Timestamp.fromMillis(startMs),
        pickupEndAt: Timestamp.fromMillis(endMs),
        safeHandoverAt: Timestamp.fromMillis(safeMs),
        effectiveCutoffAt: Timestamp.fromMillis(effectiveMs),
        policyVersion: "demo-v1",
        approvalRevision: 0,
        userFacingReason: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      return {
        resourceId: donationRef.id,
        status: "DRAFT",
        version: 1,
        serverTime: serverNowIso(),
        donationId: donationRef.id,
        eventId: eventRef.id,
      };
    });
  },
);

export const submitDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SubmitDonationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "submitDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const snap = await tx.get(donationRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = snap.data()!;

      if (d.donorUid !== auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Not your donation.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }
      if (!["DRAFT", "NEEDS_CHANGES"].includes(d.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Donation cannot be submitted in current state.");
      }
      if (!d.orgId && input.evidenceIds.length === 0) {
        fail("invalid-argument", "INVALID_INPUT", "Individual event donations require venue/event evidence.");
      }

      const evSnaps = await Promise.all(
        input.evidenceIds.map((id) => tx.get(db.collection("evidence").doc(id))),
      );
      for (const ev of evSnaps) {
        if (!ev.exists || ev.data()?.ownerUid !== auth.uid) {
          fail("permission-denied", "FORBIDDEN", "Invalid or unauthorized evidence reference.");
        }
        if (ev.get("kind") !== "EVENT_PROOF" || ev.get("scanStatus") !== "VERIFIED") {
          fail("failed-precondition", "NOT_VERIFIED", "Evidence must pass scanning before submission.");
        }
      }

      const now = Timestamp.now();
      const nextVersion = (d.version as number) + 1;
      tx.update(donationRef, { status: "SUBMITTED", version: nextVersion, updatedAt: now });
      if (d.eventId) {
        tx.update(db.collection("events").doc(d.eventId as string), {
          status: "SUBMITTED",
          venuePermissionEvidenceIds: input.evidenceIds,
          updatedAt: now,
        });
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "DONATION_SUBMITTED",
        entityType: "donation",
        entityId: donationRef.id,
        safeAfter: { status: "SUBMITTED", mode: d.mode },
        reason: "Donor submitted event donation for review",
        requestId: input.requestId,
      });

      return {
        resourceId: donationRef.id,
        status: "SUBMITTED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const reviewDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ReviewDonationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "reviewDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "REVIEWER");

      const donationRef = db.collection("donations").doc(input.donationId);
      const snap = await tx.get(donationRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = snap.data()!;

      if (d.donorUid === auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Admins cannot approve their own donation.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }

      const now = Timestamp.now();
      const nextVersion = (d.version as number) + 1;
      const statusMap: Record<typeof input.decision, string> = {
        APPROVE_SCHEDULE: "APPROVED_SCHEDULED",
        REQUEST_CHANGES: "NEEDS_CHANGES",
        REJECT: "REJECTED",
        QUARANTINE: "QUARANTINED",
      };
      const nextStatus = statusMap[input.decision];

      tx.update(donationRef, {
        status: nextStatus,
        userFacingReason: input.reason,
        approvalRevision: nextStatus === "APPROVED_SCHEDULED" ? ((d.approvalRevision as number) ?? 0) + 1 : d.approvalRevision,
        version: nextVersion,
        updatedAt: now,
      });

      if (d.eventId) {
        tx.update(db.collection("events").doc(d.eventId as string), {
          status: nextStatus,
          reviewRevision: ((d.approvalRevision as number) ?? 0) + 1,
          updatedAt: now,
        });
      }

      if (nextStatus === "QUARANTINED" || nextStatus === "REJECTED") {
        tx.delete(db.collection("publicDonations").doc(donationRef.id));
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: `DONATION_${nextStatus}`,
        entityType: "donation",
        entityId: donationRef.id,
        safeBefore: { status: d.status },
        safeAfter: { status: nextStatus },
        reason: input.reason,
        requestId: input.requestId,
      });

      enqueueInAppNotification(tx, {
        uid: d.donorUid as string,
        type: "DONATION_REVIEWED",
        localizationKey: "notif_donation_reviewed",
        resourceId: donationRef.id,
        safePayload: { status: nextStatus, reason: input.reason },
      });

      return {
        resourceId: donationRef.id,
        status: nextStatus,
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const confirmActualFood = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ConfirmActualFoodSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "confirmActualFood", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const snap = await tx.get(donationRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = snap.data()!;

      if (d.donorUid !== auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Only the donor can confirm actual food.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }
      if (d.status !== "APPROVED_SCHEDULED") {
        fail("failed-precondition", "INVALID_STATE", "Donation schedule must be approved before confirming actual food.");
      }

      const now = Timestamp.now();
      if ((d.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Collection cutoff has expired.");
      }

      const nextVersion = (d.version as number) + 1;
      tx.update(donationRef, {
        actualConfirmed: true,
        quantityTotal: input.actualPortions,
        availableQty: input.actualPortions,
        version: nextVersion,
        updatedAt: now,
      });

      return {
        resourceId: donationRef.id,
        status: d.status as string,
        version: nextVersion,
        serverTime: serverNowIso(),
        actualConfirmed: true,
        availableQty: input.actualPortions,
      };
    });
  },
);

export const openDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = DonationVersionActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    const result = await runIdempotent(auth.uid, "openDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const snap = await tx.get(donationRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = snap.data()!;

      if (d.donorUid !== auth.uid && auth.token.admin !== true) {
        fail("permission-denied", "FORBIDDEN", "Not authorized to open this donation.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }
      if (d.status !== "APPROVED_SCHEDULED") {
        fail("failed-precondition", "INVALID_STATE", "Only APPROVED_SCHEDULED donations can open.");
      }
      if (d.actualConfirmed !== true || (d.availableQty as number) <= 0) {
        fail("failed-precondition", "INVALID_STATE", "Actual food portions must be confirmed before opening (AT-16).");
      }

      const now = Timestamp.now();
      if ((d.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Collection cutoff has expired.");
      }

      const nextVersion = (d.version as number) + 1;
      const updated = { ...d, status: "OPEN", version: nextVersion };
      tx.update(donationRef, { status: "OPEN", version: nextVersion, updatedAt: now });

      if (d.mode === "DIRECT") {
        tx.set(
          db.collection("publicDonations").doc(donationRef.id),
          buildPublicDonationDoc(donationRef.id, updated, now),
        );
      }

      return {
        resourceId: donationRef.id,
        status: "OPEN",
        version: nextVersion,
        serverTime: serverNowIso(),
        mode: d.mode as string,
      };
    });

    if (result.mode === "CHARITY") {
      const fresh = await db.collection("donations").doc(input.donationId).get();
      if (fresh.exists) {
        await generateCharityOffersForDonation(input.donationId, fresh.data()!);
      }
    }

    return result;
  },
);

export const cancelDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = DonationVersionActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "cancelDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const snap = await tx.get(donationRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = snap.data()!;

      if (d.donorUid !== auth.uid && auth.token.admin !== true) {
        fail("permission-denied", "FORBIDDEN", "Not authorized to cancel this donation.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }
      if (["COMPLETED", "CANCELED", "EXPIRED", "REJECTED"].includes(d.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Donation cannot be canceled in current state.");
      }

      const now = Timestamp.now();
      const nextVersion = (d.version as number) + 1;
      tx.update(donationRef, {
        status: "CANCELED",
        userFacingReason: input.reason ?? "Canceled by donor/admin",
        version: nextVersion,
        updatedAt: now,
      });
      syncCharityOffers(tx, donationRef.id, { ...d, status: "CANCELED" }, now);
      tx.delete(db.collection("publicDonations").doc(donationRef.id));

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "DONATION_CANCELED",
        entityType: "donation",
        entityId: donationRef.id,
        safeBefore: { status: d.status },
        safeAfter: { status: "CANCELED" },
        reason: input.reason ?? "Canceled",
        requestId: input.requestId,
      });

      return {
        resourceId: donationRef.id,
        status: "CANCELED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

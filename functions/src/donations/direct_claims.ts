import { requireCollectibleDonation } from "./handover";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { enqueueInAppNotification } from "../orders/orders";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";
import { buildPublicDonationDoc } from "./donations";

const DirectClaimSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  qty: z.number().int().positive().max(50),
  expectedVersion: z.number().int().positive(),
});

const SetStewardSchema = z.object({
  requestId: z.string().uuid(),
  eventId: z.string().trim().min(2).max(120),
  uid: z.string().trim().min(2).max(128),
  active: z.boolean(),
});

const CancelClaimSchema = z.object({
  requestId: z.string().uuid(),
  claimId: z.string().trim().min(2).max(120),
  reason: z.string().trim().min(3).max(300),
  expectedVersion: z.number().int().positive(),
});

const RecordHandoverSchema = z.object({
  requestId: z.string().uuid(),
  claimId: z.string().trim().min(2).max(120),
  actualHandedOverQty: z.number().int().min(0).max(50),
  expectedVersion: z.number().int().positive(),
});

export const setEventSteward = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SetStewardSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "setEventSteward", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const eventSnap = await tx.get(db.collection("events").doc(input.eventId));
      if (!eventSnap.exists) fail("not-found", "NOT_FOUND", "Event not found.");
      const ev = eventSnap.data()!;
      if (ev.ownerUid !== auth.uid && auth.token.admin !== true) {
        fail("permission-denied", "FORBIDDEN", "Only the event donor or admin can manage stewards.");
      }

      await requireActiveUser(tx, input.uid);
      const now = Timestamp.now();
      const stewardRef = db.collection("eventStewards").doc(`${input.eventId}_${input.uid}`);
      tx.set(stewardRef, {
        eventId: input.eventId,
        uid: input.uid,
        permissions: ["COORDINATOR_BATCH", "HANDOVER"],
        active: input.active,
        grantedBy: auth.uid,
        expiresAt: Timestamp.fromMillis(now.toMillis() + 7 * 86400_000),
        updatedAt: now,
      });

      return {
        resourceId: stewardRef.id,
        status: input.active ? "ACTIVE" : "REVOKED",
        version: 1,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const reserveDirectClaim = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = DirectClaimSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid claim.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "reserveDirectClaim", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const guardRef = db.collection("claimGuards").doc(`${input.donationId}_${auth.uid}`);
      const [donationSnap, guardSnap] = await Promise.all([tx.get(donationRef), tx.get(guardRef)]);

      if (!donationSnap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = donationSnap.data()!;
      if (d.mode !== "DIRECT") {
        fail("failed-precondition", "INVALID_STATE", "This donation is charity-only.");
      }
      if (!["OPEN", "PARTIALLY_ALLOCATED"].includes(d.status as string)) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Donation is not open for claims.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation availability changed; refresh and retry.");
      }

      const now = Timestamp.now();
      if ((d.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Collection cutoff has expired.");
      }

      const maxPerClaim = (d.maxPerClaim as number | undefined) ?? 4;
      if (input.qty > maxPerClaim) {
        fail("invalid-argument", "INVALID_INPUT", `Maximum ${maxPerClaim} portions allowed per claim.`);
      }
      if (guardSnap.exists && guardSnap.data()?.active === true) {
        fail("already-exists", "CONFLICT", "You already have an active claim for this donation.");
      }

      const available = d.availableQty as number;
      if (available < input.qty) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Not enough portions remaining.");
      }

      const nextAvailable = available - input.qty;
      const nextCommitted = (d.committedQty as number) + input.qty;
      const nextStatus = nextAvailable === 0 ? "FULLY_ALLOCATED" : "PARTIALLY_ALLOCATED";
      const nextVersion = (d.version as number) + 1;

      const claimRef = db.collection("directClaims").doc();
      tx.set(claimRef, {
        donationId: donationRef.id,
        claimantUid: auth.uid,
        coordinatorUid: null,
        type: "INDIVIDUAL",
        qty: input.qty,
        actualHandedOverQty: 0,
        status: "RESERVED",
        pickupStartAt: d.pickupStartAt,
        pickupEndAt: d.pickupEndAt,
        effectiveCutoffAt: d.effectiveCutoffAt,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      tx.set(guardRef, {
        donationId: donationRef.id,
        uid: auth.uid,
        claimId: claimRef.id,
        active: true,
        updatedAt: now,
      });

      const updatedDonation = {
        ...d,
        availableQty: nextAvailable,
        committedQty: nextCommitted,
        status: nextStatus,
        version: nextVersion,
      };
      tx.update(donationRef, {
        availableQty: nextAvailable,
        committedQty: nextCommitted,
        status: nextStatus,
        version: nextVersion,
        updatedAt: now,
      });

      const pubRef = db.collection("publicDonations").doc(donationRef.id);
      if (nextAvailable === 0) {
        tx.delete(pubRef);
      } else {
        tx.set(pubRef, buildPublicDonationDoc(donationRef.id, updatedDonation, now));
      }

      enqueueInAppNotification(tx, {
        uid: auth.uid,
        type: "DIRECT_CLAIM_CONFIRMED",
        localizationKey: "notif_direct_claim",
        resourceId: claimRef.id,
        safePayload: { title: d.title, qty: input.qty, point: d.designatedCollectionPoint },
      });

      return {
        resourceId: claimRef.id,
        status: "RESERVED",
        version: 1,
        serverTime: serverNowIso(),
        claimId: claimRef.id,
      };
    });
  },
);

export const reserveCoordinatorBatch = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = DirectClaimSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid batch claim.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "reserveCoordinatorBatch", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const donationRef = db.collection("donations").doc(input.donationId);
      const donationSnap = await tx.get(donationRef);
      if (!donationSnap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = donationSnap.data()!;

      const isDonor = d.donorUid === auth.uid;
      let isSteward = false;
      if (!isDonor && d.eventId) {
        const stSnap = await tx.get(db.collection("eventStewards").doc(`${d.eventId}_${auth.uid}`));
        isSteward = stSnap.exists && stSnap.data()?.active === true;
      }
      if (!isDonor && !isSteward) {
        fail("permission-denied", "FORBIDDEN", "Only the host or an authorized steward can reserve walk-in batches.");
      }
      if (d.mode !== "DIRECT") {
        fail("failed-precondition", "INVALID_STATE", "Batch walk-in claims apply to DIRECT mode only.");
      }
      if (!["OPEN", "PARTIALLY_ALLOCATED"].includes(d.status as string)) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Donation is not open.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }

      const now = Timestamp.now();
      if ((d.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Collection cutoff has expired.");
      }

      const available = d.availableQty as number;
      if (available < input.qty) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Not enough portions remaining.");
      }

      const nextAvailable = available - input.qty;
      const nextCommitted = (d.committedQty as number) + input.qty;
      const nextStatus = nextAvailable === 0 ? "FULLY_ALLOCATED" : "PARTIALLY_ALLOCATED";
      const nextVersion = (d.version as number) + 1;

      const claimRef = db.collection("directClaims").doc();
      tx.set(claimRef, {
        donationId: donationRef.id,
        claimantUid: null,
        coordinatorUid: auth.uid,
        type: "COORDINATOR_BATCH",
        qty: input.qty,
        actualHandedOverQty: 0,
        status: "RESERVED",
        pickupStartAt: d.pickupStartAt,
        pickupEndAt: d.pickupEndAt,
        effectiveCutoffAt: d.effectiveCutoffAt,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      const updatedDonation = {
        ...d,
        availableQty: nextAvailable,
        committedQty: nextCommitted,
        status: nextStatus,
        version: nextVersion,
      };
      tx.update(donationRef, {
        availableQty: nextAvailable,
        committedQty: nextCommitted,
        status: nextStatus,
        version: nextVersion,
        updatedAt: now,
      });

      const pubRef = db.collection("publicDonations").doc(donationRef.id);
      if (nextAvailable === 0) {
        tx.delete(pubRef);
      } else {
        tx.set(pubRef, buildPublicDonationDoc(donationRef.id, updatedDonation, now));
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "COORDINATOR_BATCH_RESERVED",
        entityType: "directClaim",
        entityId: claimRef.id,
        safeAfter: { donationId: donationRef.id, qty: input.qty },
        reason: "Bounded walk-in batch reserved without collecting beneficiary PII",
        requestId: input.requestId,
      });

      return {
        resourceId: claimRef.id,
        status: "RESERVED",
        version: 1,
        serverTime: serverNowIso(),
        claimId: claimRef.id,
      };
    });
  },
);

export const cancelDirectClaim = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = CancelClaimSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "cancelDirectClaim", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const claimRef = db.collection("directClaims").doc(input.claimId);
      const claimSnap = await tx.get(claimRef);
      if (!claimSnap.exists) fail("not-found", "NOT_FOUND", "Claim not found.");
      const claim = claimSnap.data()!;
      if ((claim.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Claim changed concurrently.");
      }
      if (claim.status !== "RESERVED") {
        fail("failed-precondition", "INVALID_STATE", "Only RESERVED claims can be canceled.");
      }

      const donationRef = db.collection("donations").doc(claim.donationId as string);
      const donationSnap = await tx.get(donationRef);
      const d = donationSnap.data()!;

      const isOwner = claim.claimantUid === auth.uid || claim.coordinatorUid === auth.uid;
      const isDonor = d.donorUid === auth.uid;
      if (!isOwner && !isDonor) {
        fail("permission-denied", "FORBIDDEN", "Not authorized to cancel this claim.");
      }

      const now = Timestamp.now();
      const qty = claim.qty as number;
      const canRelease =
        ["OPEN", "PARTIALLY_ALLOCATED", "FULLY_ALLOCATED"].includes(d.status as string) &&
        (d.effectiveCutoffAt as Timestamp).toMillis() > now.toMillis();

      const nextClaimVersion = (claim.version as number) + 1;
      tx.update(claimRef, {
        status: "CANCELED",
        reason: input.reason,
        version: nextClaimVersion,
        updatedAt: now,
      });

      if (claim.type === "INDIVIDUAL" && claim.claimantUid) {
        tx.set(
          db.collection("claimGuards").doc(`${d.id ?? claim.donationId}_${claim.claimantUid}`),
          { active: false, updatedAt: now },
          { merge: true },
        );
      }

      const nextCommitted = Math.max(0, (d.committedQty as number) - qty);
      const nextAvailable = canRelease ? (d.availableQty as number) + qty : (d.availableQty as number);
      const nextWithdrawn = canRelease ? (d.withdrawnQty as number) : (d.withdrawnQty as number) + qty;
      const nextStatus =
        canRelease && nextAvailable > 0
          ? nextCommitted > 0
            ? "PARTIALLY_ALLOCATED"
            : "OPEN"
          : (d.status as string);
      const nextDonationVersion = (d.version as number) + 1;

      tx.update(donationRef, {
        committedQty: nextCommitted,
        availableQty: nextAvailable,
        withdrawnQty: nextWithdrawn,
        status: nextStatus,
        version: nextDonationVersion,
        updatedAt: now,
      });

      if (canRelease && nextAvailable > 0) {
        tx.set(
          db.collection("publicDonations").doc(donationRef.id),
          buildPublicDonationDoc(
            donationRef.id,
            { ...d, availableQty: nextAvailable, status: nextStatus, version: nextDonationVersion },
            now,
          ),
        );
      }

      return {
        resourceId: claimRef.id,
        status: "CANCELED",
        version: nextClaimVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const recordBatchHandover = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = RecordHandoverSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid handover.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "recordBatchHandover", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const claimRef = db.collection("directClaims").doc(input.claimId);
      const claimSnap = await tx.get(claimRef);
      if (!claimSnap.exists) fail("not-found", "NOT_FOUND", "Claim not found.");
      const claim = claimSnap.data()!;
      if ((claim.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Claim changed concurrently.");
      }
      if (claim.status !== "RESERVED") {
        fail("failed-precondition", "INVALID_STATE", "Claim already handed over or canceled.");
      }

      const donationRef = db.collection("donations").doc(claim.donationId as string);
      const donationSnap = await tx.get(donationRef);
      const now = Timestamp.now();
      const d = requireCollectibleDonation(donationSnap.data(), now);
      const isDonor = d.donorUid === auth.uid;
      let isSteward = false;
      if (!isDonor && d.eventId) {
        const stSnap = await tx.get(db.collection("eventStewards").doc(`${d.eventId}_${auth.uid}`));
        isSteward = stSnap.exists && stSnap.data()?.active === true;
      }
      if (!isDonor && !isSteward) {
        fail("permission-denied", "FORBIDDEN", "Only donor or authorized steward can record handover.");
      }

      const claimQty = claim.qty as number;
      if (input.actualHandedOverQty > claimQty) {
        fail("invalid-argument", "INVALID_INPUT", "Handed over quantity cannot exceed reserved claim.");
      }

      const uncollected = claimQty - input.actualHandedOverQty;
      const nextCommitted = Math.max(0, (d.committedQty as number) - claimQty);
      const nextHandedOver = (d.handedOverQty as number) + input.actualHandedOverQty;
      const nextWithdrawn = (d.withdrawnQty as number) + uncollected;
      const nextDonationStatus =
        (d.availableQty as number) === 0 && nextCommitted === 0 ? "COMPLETED" : (d.status as string);

      if (d.availableQty > 0) {
        tx.update(db.collection("publicDonations").doc(donationRef.id), {
          version: d.version + 1, updatedAt: now,
        });
      }
      const nextClaimVersion = (claim.version as number) + 1;
      tx.update(claimRef, {
        status: "COLLECTED",
        actualHandedOverQty: input.actualHandedOverQty,
        version: nextClaimVersion,
        updatedAt: now,
      });
      tx.update(donationRef, {
        committedQty: nextCommitted,
        handedOverQty: nextHandedOver,
        withdrawnQty: nextWithdrawn,
        status: nextDonationStatus,
        version: (d.version as number) + 1,
        updatedAt: now,
      });

      return {
        resourceId: claimRef.id,
        status: "COLLECTED",
        version: nextClaimVersion,
        serverTime: serverNowIso(),
        actualHandedOverQty: input.actualHandedOverQty,
      };
    });
  },
);

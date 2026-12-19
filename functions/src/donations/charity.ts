import { syncCharityOffers } from "./matching";
import { requireCollectibleDonation } from "./handover";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { enqueueInAppNotification } from "../orders/orders";
import { karachiDayKey } from "../orders/pickup";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";

const UpdateCharityProfileSchema = z.object({
  requestId: z.string().uuid(),
  orgId: z.string().trim().min(2).max(120),
  fields: z.object({
    enabled: z.boolean().optional(),
    serviceAreaIds: z.array(z.string().trim().min(1).max(40)).min(1).max(20).optional(),
    foodCapabilities: z.array(z.enum(["PREPARED", "PACKAGED", "PRODUCE"])).min(1).max(3).optional(),
    handlesChilled: z.boolean().optional(),
    capacityPerDay: z.number().int().positive().max(5000).optional(),
    maxPerPickup: z.number().int().positive().max(1000).optional(),
    operatingHours: z.string().trim().min(2).max(120).optional(),
  }),
});

const AcceptDonationSchema = z.object({
  requestId: z.string().uuid(),
  donationId: z.string().trim().min(2).max(120),
  charityOrgId: z.string().trim().min(2).max(120),
  qty: z.number().int().positive().max(2000),
  eta: z.string().datetime(),
  expectedVersion: z.number().int().positive(),
});

const ScheduleCollectionSchema = z.object({
  requestId: z.string().uuid(),
  allocationId: z.string().trim().min(2).max(120),
  eta: z.string().datetime(),
  expectedVersion: z.number().int().positive(),
});

const CancelAllocationSchema = z.object({
  requestId: z.string().uuid(),
  allocationId: z.string().trim().min(2).max(120),
  reason: z.string().trim().min(3).max(300),
  expectedVersion: z.number().int().positive(),
});

const ConfirmCharityPickupSchema = z.object({
  requestId: z.string().uuid(),
  allocationId: z.string().trim().min(2).max(120),
  actualCollectedQty: z.number().int().min(0).max(2000),
  expectedVersion: z.number().int().positive(),
});

const RecordDistributionSchema = z.object({
  requestId: z.string().uuid(),
  allocationId: z.string().trim().min(2).max(120),
  distributedQty: z.number().int().min(0).max(2000),
  discardedQty: z.number().int().min(0).max(2000),
  coarseArea: z.string().trim().min(2).max(80),
  reason: z.string().trim().max(300).optional(),
  expectedVersion: z.number().int().positive(),
});

const PrivateHandoverSchema = z.object({
  resourceType: z.enum(["DONATION", "ALLOCATION"]),
  id: z.string().trim().min(2).max(120),
});

async function requireCharityMember(
  tx: FirebaseFirestore.Transaction,
  orgId: string,
  uid: string,
  manage = false,
) {
  const db = getFirestore();
  const [orgSnap, memSnap] = await Promise.all([
    tx.get(db.collection("organizations").doc(orgId)),
    tx.get(db.collection("memberships").doc(`${orgId}_${uid}`)),
  ]);
  if (!orgSnap.exists || orgSnap.data()?.status !== "ACTIVE" || orgSnap.data()?.type !== "CHARITY") {
    fail("permission-denied", "FORBIDDEN", "Organization is not an active verified charity.");
  }
  if (!memSnap.exists || memSnap.data()?.active !== true) {
    fail("permission-denied", "FORBIDDEN", "Caller is not an active member of this charity.");
  }
  const member = memSnap.data()!;
  if (manage && member.memberRole !== "OWNER" && !member.permissions?.includes("MANAGE_ORG")) {
    fail("permission-denied", "FORBIDDEN", "Only charity managers can change collection settings.");
  }
  return orgSnap.data()!;
}

export const updateCharityProfile = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = UpdateCharityProfileSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "updateCharityProfile", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireCharityMember(tx, input.orgId, auth.uid, true);

      const now = Timestamp.now();
      const dayKey = karachiDayKey(now);
      const capSnap = await tx.get(db.collection("charityCapacity").doc(`${input.orgId}_${dayKey}`));
      const usedToday = capSnap.exists
        ? ((capSnap.data()?.committedQty as number | undefined) ?? 0) +
          ((capSnap.data()?.collectedQty as number | undefined) ?? 0)
        : 0;

      if (input.fields.capacityPerDay !== undefined && input.fields.capacityPerDay < usedToday) {
        fail(
          "failed-precondition",
          "INVALID_STATE",
          `Capacity cannot be lowered below today's committed + collected (${usedToday}).`,
        );
      }

      const profRef = db.collection("charityProfiles").doc(input.orgId);
      tx.set(
        profRef,
        {
          ...input.fields,
          updatedAt: now,
          schemaVersion: SCHEMA_VERSION,
        },
        { merge: true },
      );

      return {
        resourceId: input.orgId,
        status: "UPDATED",
        version: 1,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const acceptDonation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = AcceptDonationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid acceptance.");
    }
    const input = parsed.data;
    const etaMs = Date.parse(input.eta);
    if (Number.isNaN(etaMs)) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid ETA timestamp.");
    }
    const db = getFirestore();

    return runIdempotent(auth.uid, "acceptDonation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const org = await requireCharityMember(tx, input.charityOrgId, auth.uid);

      const donRef = db.collection("donations").doc(input.donationId);
      const profRef = db.collection("charityProfiles").doc(input.charityOrgId);
      const now = Timestamp.now();
      const dayKey = karachiDayKey(Timestamp.fromMillis(etaMs));
      const capRef = db.collection("charityCapacity").doc(`${input.charityOrgId}_${dayKey}`);

      const [donSnap, profSnap, capSnap] = await Promise.all([
        tx.get(donRef),
        tx.get(profRef),
        tx.get(capRef),
      ]);

      if (!donSnap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
      const d = donSnap.data()!;
      if (d.mode !== "CHARITY") {
        fail("failed-precondition", "INVALID_STATE", "Donation is not in CHARITY mode.");
      }
      if (!["OPEN", "PARTIALLY_ALLOCATED"].includes(d.status as string)) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Donation is no longer open for allocation.");
      }
      if ((d.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Donation changed concurrently.");
      }

      const cutoffMs = (d.effectiveCutoffAt as Timestamp).toMillis();
      if (cutoffMs <= now.toMillis() || etaMs > cutoffMs) {
        fail("failed-precondition", "EXPIRED", "ETA must be within the safe collection window.");
      }

      if (!profSnap.exists || profSnap.data()?.enabled !== true) {
        fail("failed-precondition", "FORBIDDEN", "Charity profile is not enabled.");
      }
      const prof = profSnap.data()!;
      if (input.qty > (prof.maxPerPickup ?? 1000)) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Pickup exceeds the charity's per-trip capacity.");
      }
      if (["CHILLED", "FROZEN"].includes(d.storageType) && prof.handlesChilled !== true) {
        fail("failed-precondition", "UNSAFE", "Cold storage capability is required.");
      }
      const areas = (prof.serviceAreaIds as string[] | undefined) ?? [];
      const caps = (prof.foodCapabilities as string[] | undefined) ?? [];
      if (!areas.includes(d.areaId as string) || !caps.includes(d.foodType as string)) {
        fail("permission-denied", "FORBIDDEN", "Charity is not eligible for this area or food type.");
      }

      const available = d.availableQty as number;
      if (available < input.qty) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Requested portions exceed remaining available.");
      }

      const limit = (prof.capacityPerDay as number | undefined) ?? 0;
      const cap = capSnap.exists ? capSnap.data()! : { committedQty: 0, collectedQty: 0 };
      const curCommitted = (cap.committedQty as number | undefined) ?? 0;
      const curCollected = (cap.collectedQty as number | undefined) ?? 0;
      if (curCommitted + curCollected + input.qty > limit) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Daily charity capacity limit exceeded.");
      }

      const nextAvailable = available - input.qty;
      const nextDonCommitted = (d.committedQty as number) + input.qty;
      const nextDonStatus = nextAvailable === 0 ? "FULLY_ALLOCATED" : "PARTIALLY_ALLOCATED";
      const nextDonVersion = (d.version as number) + 1;

      const allocRef = db.collection("allocations").doc();
      tx.set(allocRef, {
        donationId: donRef.id,
        charityOrgId: input.charityOrgId,
        charityName: org.displayName,
        donorUid: d.donorUid,
        title: d.title,
        areaId: d.areaId,
        committedQty: input.qty,
        actualCollectedQty: 0,
        distributedQty: 0,
        discardedQty: 0,
        status: "ACCEPTED",
        capacityDayKey: dayKey,
        scheduledAt: Timestamp.fromMillis(etaMs),
        collectionAt: null,
        distributionAt: null,
        coarseDistributionArea: null,
        reason: null,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      const changes = {
        availableQty: nextAvailable,
        committedQty: nextDonCommitted,
        status: nextDonStatus,
        version: nextDonVersion,
        updatedAt: now,
      };
      tx.update(donRef, changes);
      syncCharityOffers(tx, donRef.id, { ...d, ...changes }, now);

      tx.set(
        capRef,
        {
          orgId: input.charityOrgId,
          dayKey,
          limit,
          committedQty: curCommitted + input.qty,
          collectedQty: curCollected,
          version: ((cap.version as number | undefined) ?? 0) + 1,
          updatedAt: now,
        },
        { merge: true },
      );

      tx.delete(
        db.collection("charityOffers").doc(input.charityOrgId).collection("items").doc(donRef.id),
      );

      enqueueInAppNotification(tx, {
        uid: d.donorUid as string,
        type: "CHARITY_ALLOCATION_ACCEPTED",
        localizationKey: "notif_charity_accepted",
        resourceId: allocRef.id,
        safePayload: { charityName: org.displayName, qty: input.qty },
      });

      return {
        resourceId: allocRef.id,
        status: "ACCEPTED",
        version: 1,
        serverTime: serverNowIso(),
        allocationId: allocRef.id,
      };
    });
  },
);

export const scheduleCollection = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ScheduleCollectionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const etaMs = Date.parse(input.eta);
    if (Number.isNaN(etaMs)) fail("invalid-argument", "INVALID_INPUT", "Invalid ETA.");
    const db = getFirestore();

    return runIdempotent(auth.uid, "scheduleCollection", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const allocRef = db.collection("allocations").doc(input.allocationId);
      const allocSnap = await tx.get(allocRef);
      if (!allocSnap.exists) fail("not-found", "NOT_FOUND", "Allocation not found.");
      const a = allocSnap.data()!;
      await requireCharityMember(tx, a.charityOrgId as string, auth.uid);

      if ((a.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Allocation changed concurrently.");
      }
      if (!["ACCEPTED", "COLLECTION_SCHEDULED"].includes(a.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Cannot schedule collection in current state.");
      }

      const nextVersion = (a.version as number) + 1;
      tx.update(allocRef, {
        status: "COLLECTION_SCHEDULED",
        scheduledAt: Timestamp.fromMillis(etaMs),
        version: nextVersion,
        updatedAt: Timestamp.now(),
      });

      return {
        resourceId: allocRef.id,
        status: "COLLECTION_SCHEDULED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const cancelAllocation = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = CancelAllocationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "cancelAllocation", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const allocRef = db.collection("allocations").doc(input.allocationId);
      const allocSnap = await tx.get(allocRef);
      if (!allocSnap.exists) fail("not-found", "NOT_FOUND", "Allocation not found.");
      const a = allocSnap.data()!;

      if ((a.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Allocation changed concurrently.");
      }
      if (!["ACCEPTED", "COLLECTION_SCHEDULED"].includes(a.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Only uncollected allocations can be canceled.");
      }

      const isDonor = a.donorUid === auth.uid;
      if (!isDonor) {
        await requireCharityMember(tx, a.charityOrgId as string, auth.uid);
      }

      const donRef = db.collection("donations").doc(a.donationId as string);
      const capRef = db.collection("charityCapacity").doc(`${a.charityOrgId}_${a.capacityDayKey}`);
      const [donSnap, capSnap] = await Promise.all([tx.get(donRef), tx.get(capRef)]);

      const now = Timestamp.now();
      const qty = a.committedQty as number;
      const nextVersion = (a.version as number) + 1;

      tx.update(allocRef, {
        status: "CANCELED",
        reason: input.reason,
        version: nextVersion,
        updatedAt: now,
      });

      if (capSnap.exists) {
        const cap = capSnap.data()!;
        tx.update(capRef, {
          committedQty: Math.max(0, (cap.committedQty as number) - qty),
          updatedAt: now,
        });
      }

      if (donSnap.exists) {
        const d = donSnap.data()!;
        const canRelease =
          ["OPEN", "PARTIALLY_ALLOCATED", "FULLY_ALLOCATED"].includes(d.status as string) &&
          (d.effectiveCutoffAt as Timestamp).toMillis() > now.toMillis();
        const nextCommitted = Math.max(0, (d.committedQty as number) - qty);
        const nextAvailable = canRelease ? (d.availableQty as number) + qty : (d.availableQty as number);
        const nextWithdrawn = canRelease ? (d.withdrawnQty as number) : (d.withdrawnQty as number) + qty;
        const nextDonStatus =
          canRelease && nextAvailable > 0
            ? nextCommitted > 0
              ? "PARTIALLY_ALLOCATED"
              : "OPEN"
            : (d.status as string);
        const changes = {
          committedQty: nextCommitted,
          availableQty: nextAvailable,
          withdrawnQty: nextWithdrawn,
          status: nextDonStatus,
          version: (d.version as number) + 1,
          updatedAt: now,
        };
        tx.update(donRef, changes);
        syncCharityOffers(tx, donRef.id, { ...d, ...changes }, now);
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "ALLOCATION_CANCELED",
        entityType: "allocation",
        entityId: allocRef.id,
        safeAfter: { status: "CANCELED", qty },
        reason: input.reason,
        requestId: input.requestId,
      });

      return {
        resourceId: allocRef.id,
        status: "CANCELED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const confirmCharityPickup = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ConfirmCharityPickupSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "confirmCharityPickup", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const allocRef = db.collection("allocations").doc(input.allocationId);
      const allocSnap = await tx.get(allocRef);
      if (!allocSnap.exists) fail("not-found", "NOT_FOUND", "Allocation not found.");
      const a = allocSnap.data()!;

      const isDonor = a.donorUid === auth.uid;
      if (!isDonor) {
        await requireCharityMember(tx, a.charityOrgId as string, auth.uid);
      }
      if ((a.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Allocation changed concurrently.");
      }
      if (!["ACCEPTED", "COLLECTION_SCHEDULED"].includes(a.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Allocation already collected or canceled.");
      }

      const committed = a.committedQty as number;
      if (input.actualCollectedQty > committed) {
        fail("invalid-argument", "INVALID_INPUT", "Collected quantity cannot exceed committed quantity.");
      }

      const donRef = db.collection("donations").doc(a.donationId as string);
      const capRef = db.collection("charityCapacity").doc(`${a.charityOrgId}_${a.capacityDayKey}`);
      const [donSnap, capSnap] = await Promise.all([tx.get(donRef), tx.get(capRef)]);

      const now = Timestamp.now();
      const d = requireCollectibleDonation(donSnap.data(), now);
      const uncollected = committed - input.actualCollectedQty;
      const nextVersion = (a.version as number) + 1;

      tx.update(allocRef, {
        status: "COLLECTED",
        actualCollectedQty: input.actualCollectedQty,
        collectionAt: now,
        version: nextVersion,
        updatedAt: now,
      });

      if (capSnap.exists) {
        const cap = capSnap.data()!;
        tx.update(capRef, {
          committedQty: Math.max(0, (cap.committedQty as number) - committed),
          collectedQty: (cap.collectedQty as number) + input.actualCollectedQty,
          updatedAt: now,
        });
      }

      const remaining = (d.committedQty as number) - committed;
      const changes = {
        committedQty: remaining,
        status: d.availableQty === 0 && remaining === 0 ? "COMPLETED" : d.status,
        handedOverQty: (d.handedOverQty as number) + input.actualCollectedQty,
        withdrawnQty: (d.withdrawnQty as number) + uncollected,
        version: (d.version as number) + 1,
        updatedAt: now,
      };
      tx.update(donRef, changes);
      syncCharityOffers(tx, donRef.id, { ...d, ...changes }, now);

      return {
        resourceId: allocRef.id,
        status: "COLLECTED",
        version: nextVersion,
        serverTime: serverNowIso(),
        actualCollectedQty: input.actualCollectedQty,
      };
    });
  },
);

export const recordDistribution = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = RecordDistributionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "recordDistribution", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const allocRef = db.collection("allocations").doc(input.allocationId);
      const allocSnap = await tx.get(allocRef);
      if (!allocSnap.exists) fail("not-found", "NOT_FOUND", "Allocation not found.");
      const a = allocSnap.data()!;
      await requireCharityMember(tx, a.charityOrgId as string, auth.uid);

      if ((a.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Allocation changed concurrently.");
      }
      if (a.status !== "COLLECTED") {
        fail("failed-precondition", "INVALID_STATE", "Only COLLECTED allocations can record distribution.");
      }

      const collected = a.actualCollectedQty as number;
      if (input.distributedQty + input.discardedQty !== collected) {
        fail(
          "invalid-argument",
          "INVALID_INPUT",
          `Distributed (${input.distributedQty}) + discarded (${input.discardedQty}) must equal collected (${collected}).`,
        );
      }

      const now = Timestamp.now();
      const dayKey = karachiDayKey(now);
      const nextStatus = input.discardedQty > 0 ? "PARTIALLY_DISTRIBUTED" : "DISTRIBUTED";
      const nextVersion = (a.version as number) + 1;

      tx.update(allocRef, {
        status: nextStatus,
        distributedQty: input.distributedQty,
        discardedQty: input.discardedQty,
        coarseDistributionArea: input.coarseArea,
        reason: input.reason ?? null,
        distributionAt: now,
        version: nextVersion,
        updatedAt: now,
      });

      const metricRef = db.collection("metricsDaily").doc(`charity_${a.charityOrgId}_${dayKey}`);
      tx.set(
        metricRef,
        {
          scopeType: "ORG",
          scopeId: a.charityOrgId,
          dayKey,
          collectedPortions: FieldValue.increment(collected),
          distributedPortions: FieldValue.increment(input.distributedQty),
          discardedPortions: FieldValue.increment(input.discardedQty),
          reconciledAt: now,
          schemaVersion: SCHEMA_VERSION,
        },
        { merge: true },
      );

      enqueueInAppNotification(tx, {
        uid: a.donorUid as string,
        type: "CHARITY_DISTRIBUTION_RECORDED",
        localizationKey: "notif_distribution_recorded",
        resourceId: allocRef.id,
        safePayload: {
          charityName: a.charityName,
          distributedQty: input.distributedQty,
          coarseArea: input.coarseArea,
        },
      });

      return {
        resourceId: allocRef.id,
        status: nextStatus,
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const getPrivateHandoverDetails = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = PrivateHandoverSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid handover query.");
    }
    const input = parsed.data;
    const db = getFirestore();

    const userSnap = await db.collection("users").doc(auth.uid).get();
    if (!userSnap.exists || userSnap.data()?.status !== "ACTIVE") {
      fail("permission-denied", "FORBIDDEN", "Active account required.");
    }

    let donationId = input.id;
    if (input.resourceType === "ALLOCATION") {
      const allocSnap = await db.collection("allocations").doc(input.id).get();
      if (!allocSnap.exists) fail("not-found", "NOT_FOUND", "Allocation not found.");
      const alloc = allocSnap.data()!;
      const memSnap = await db
        .collection("memberships")
        .doc(`${alloc.charityOrgId}_${auth.uid}`)
        .get();
      if (alloc.donorUid !== auth.uid && (!memSnap.exists || memSnap.data()?.active !== true)) {
        fail("permission-denied", "FORBIDDEN", "Not authorized for this allocation.");
      }
      donationId = alloc.donationId as string;
    }

    const donSnap = await db.collection("donations").doc(donationId).get();
    if (!donSnap.exists) fail("not-found", "NOT_FOUND", "Donation not found.");
    const d = donSnap.data()!;

    if (d.donorUid !== auth.uid) {
      // Must have a confirmed allocation for this donation
      const mems = await db
        .collection("memberships")
        .where("uid", "==", auth.uid)
        .where("active", "==", true)
        .get();
      const orgIds = mems.docs.map((m) => m.data().orgId as string);
      if (orgIds.length === 0) {
        fail("permission-denied", "FORBIDDEN", "No active allocation for this donation.");
      }
      const allocs = await db
        .collection("allocations")
        .where("donationId", "==", donationId)
        .where("charityOrgId", "in", orgIds.slice(0, 10))
        .limit(1)
        .get();
      if (allocs.empty) {
        fail("permission-denied", "FORBIDDEN", "Only confirmed charities can view private venue details.");
      }
    }

    const evSnap = d.eventId ? await db.collection("events").doc(d.eventId as string).get() : null;
    const ev = evSnap?.exists ? evSnap.data()! : {};
    return {
      resourceId: donationId,
      status: d.status,
      version: d.version ?? 1,
      serverTime: serverNowIso(),
      designatedCollectionPoint: d.designatedCollectionPoint,
      privateVenue: ev.privateVenue ?? null,
      contactName: ev.contact?.name ?? null,
    };
  },
);

import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { SCHEMA_VERSION, serverNowIso } from "../shared/types";
import {
  LISTING_TYPES,
  type ListingType,
  SafetyInputSchema,
  validateSafetyAndTiming,
} from "./safety";

const ListingFieldsSchema = z.object({
  title: z.string().trim().min(3).max(100),
  description: z.string().trim().min(5).max(600),
  photoRefs: z.array(z.string().trim().min(1).max(300)).max(5).default([]),
  quantityTotal: z.number().int().positive().max(1000),
  unitLabel: z.string().trim().min(1).max(40),
  packWeightGrams: z.number().int().positive().max(50000).optional(),
  priceOriginalPaisa: z.number().int().positive().max(100_000_000),
  priceSalePaisa: z.number().int().positive().max(100_000_000),
  batchId: z.string().trim().min(2).max(80).optional(),
  pickupStartAt: z.string().datetime(),
  pickupEndAt: z.string().datetime(),
  safeHandoverAt: z.string().datetime(),
  safety: SafetyInputSchema,
});

const CreateListingSchema = z.object({
  requestId: z.string().uuid(),
  orgId: z.string().trim().min(2).max(120),
  type: z.enum(LISTING_TYPES),
  listingFields: ListingFieldsSchema,
});

const UpdateListingSchema = z.object({
  requestId: z.string().uuid(),
  listingId: z.string().trim().min(2).max(120),
  expectedVersion: z.number().int().positive(),
  fields: z.object({
    title: z.string().trim().min(3).max(100).optional(),
    description: z.string().trim().min(5).max(600).optional(),
    priceOriginalPaisa: z.number().int().positive().max(100_000_000).optional(),
    priceSalePaisa: z.number().int().positive().max(100_000_000).optional(),
  }),
});

const ListingStateActionSchema = z.object({
  requestId: z.string().uuid(),
  listingId: z.string().trim().min(2).max(120),
  expectedVersion: z.number().int().positive(),
});

const AdjustStockSchema = z.object({
  requestId: z.string().uuid(),
  listingId: z.string().trim().min(2).max(120),
  qtyDelta: z.number().int().refine((v) => v !== 0, "qtyDelta cannot be 0"),
  reason: z.string().trim().min(3).max(300),
  expectedVersion: z.number().int().positive(),
});

async function requireActiveMerchantMember(
  tx: FirebaseFirestore.Transaction,
  orgId: string,
  uid: string,
  listingType: ListingType,
) {
  const db = getFirestore();
  const orgSnap = await tx.get(db.collection("organizations").doc(orgId));
  if (!orgSnap.exists || orgSnap.data()?.status !== "ACTIVE") {
    fail("permission-denied", "FORBIDDEN", "Organization is not active.");
  }
  const org = orgSnap.data()!;
  const memSnap = await tx.get(db.collection("memberships").doc(`${orgId}_${uid}`));
  if (!memSnap.exists || memSnap.data()?.active !== true) {
    fail("permission-denied", "FORBIDDEN", "Caller is not an active member of this organization.");
  }
  const categories = (org.verifiedCategories as string[] | undefined) ?? [];
  if (!categories.includes(listingType)) {
    fail("permission-denied", "FORBIDDEN", `Organization is not verified for ${listingType} listings.`);
  }
  return org;
}

async function getActiveSafetyPolicy(tx: FirebaseFirestore.Transaction) {
  const db = getFirestore();
  const cfgSnap = await tx.get(db.collection("config").doc("activePolicy"));
  if (!cfgSnap.exists) {
    fail("failed-precondition", "INVALID_STATE", "No active safety policy configured.");
  }
  const policyId = cfgSnap.data()?.policyVersionId as string | undefined;
  if (!policyId) {
    fail("failed-precondition", "INVALID_STATE", "Active safety policy pointer missing.");
  }
  const policySnap = await tx.get(db.collection("policies").doc(policyId));
  if (!policySnap.exists || policySnap.data()?.policyStatus !== "ACTIVE") {
    fail("failed-precondition", "INVALID_STATE", "Safety policy is not active.");
  }
  return { policyId, policy: policySnap.data()! };
}

function buildPublicProjection(
  listingId: string,
  listing: Record<string, unknown>,
  org: FirebaseFirestore.DocumentData,
) {
  const safety = listing.safety as Record<string, unknown>;
  return {
    listingId,
    orgId: listing.orgId,
    orgName: org.displayName,
    verificationBadge: "PLATFORM_VERIFIED",
    type: listing.type,
    title: listing.title,
    description: listing.description,
    photoRefs: listing.photoRefs ?? [],
    unitLabel: listing.unitLabel,
    packWeightGrams: listing.packWeightGrams ?? null,
    availableQty: listing.availableQty,
    priceOriginalPaisa: listing.priceOriginalPaisa,
    priceSalePaisa: listing.priceSalePaisa,
    pickupStartAt: listing.pickupStartAt,
    pickupEndAt: listing.pickupEndAt,
    effectiveCutoffAt: listing.effectiveCutoffAt,
    markedDateType: safety.markedDateType ?? null,
    markedDateRaw: safety.markedDateRaw ?? null,
    produceCondition: safety.produceCondition ?? null,
    allergenStatus: safety.allergenStatus,
    allergenList: safety.allergenList ?? [],
    storageType: safety.storageType,
    storageDeclaration: safety.storageDeclaration,
    cityId: listing.cityId,
    areaId: listing.areaId,
    status: "ACTIVE",
    version: listing.version,
    updatedAt: Timestamp.now(),
  };
}

export const createListing = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = CreateListingSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid listing.");
    }
    const input = parsed.data;
    const f = input.listingFields;
    if (f.priceSalePaisa >= f.priceOriginalPaisa) {
      fail("invalid-argument", "INVALID_INPUT", "Discounted sale price must be lower than original price.");
    }

    const db = getFirestore();
    return runIdempotent(auth.uid, "createListing", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const org = await requireActiveMerchantMember(tx, input.orgId, auth.uid, input.type);
      const { policyId, policy } = await getActiveSafetyPolicy(tx);
      const now = Timestamp.now();

      const timing = validateSafetyAndTiming({
        type: input.type,
        safety: f.safety,
        pickupStartIso: f.pickupStartAt,
        pickupEndIso: f.pickupEndAt,
        safeHandoverIso: f.safeHandoverAt,
        batchId: f.batchId,
        packWeightGrams: f.packWeightGrams,
        nowMs: now.toMillis(),
        cutoffHourPkt: (policy.defaultDateOnlyCutoffHourPkt as number | undefined) ?? 18,
      });

      const listingRef = db.collection("listings").doc();
      tx.set(listingRef, {
        orgId: input.orgId,
        creatorUid: auth.uid,
        type: input.type,
        title: f.title,
        description: f.description,
        photoRefs: f.photoRefs,
        status: "DRAFT",
        quantityTotal: f.quantityTotal,
        availableQty: f.quantityTotal,
        reservedQty: 0,
        collectedQty: 0,
        withdrawnQty: 0,
        unitLabel: f.unitLabel,
        packWeightGrams: f.packWeightGrams ?? null,
        priceOriginalPaisa: f.priceOriginalPaisa,
        priceSalePaisa: f.priceSalePaisa,
        version: 1,
        batchId: f.batchId ?? listingRef.id,
        pickupStartAt: timing.pickupStartAt,
        pickupEndAt: timing.pickupEndAt,
        safeHandoverAt: timing.safeHandoverAt,
        effectiveCutoffAt: timing.effectiveCutoffAt,
        cityId: org.cityId,
        areaId: org.areaId,
        policyVersion: policyId,
        safety: {
          ...f.safety,
          markedDateCutoffAt: timing.markedDateCutoffAt,
          safetyDeclarationAt: now,
          recalled: false,
          quarantineReason: null,
        },
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      return {
        resourceId: listingRef.id,
        status: "DRAFT",
        version: 1,
        serverTime: serverNowIso(),
        listingId: listingRef.id,
      };
    });
  },
);

export const publishListing = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ListingStateActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "publishListing", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const listingRef = db.collection("listings").doc(input.listingId);
      const snap = await tx.get(listingRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = snap.data()!;
      if ((listing.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Listing changed concurrently.");
      }
      if (listing.status !== "DRAFT") {
        fail("failed-precondition", "INVALID_STATE", "Only DRAFT listings can be published.");
      }
      const org = await requireActiveMerchantMember(
        tx,
        listing.orgId as string,
        auth.uid,
        listing.type as ListingType,
      );
      await getActiveSafetyPolicy(tx);

      const now = Timestamp.now();
      if (listing.safety?.recalled === true) {
        fail("failed-precondition", "UNSAFE", "Recalled listing cannot be published.");
      }
      if ((listing.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Listing cutoff has expired.");
      }
      if ((listing.availableQty as number) <= 0) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "Available quantity must be positive.");
      }

      const nextVersion = (listing.version as number) + 1;
      const updated = { ...listing, status: "ACTIVE", version: nextVersion, updatedAt: now };
      tx.update(listingRef, { status: "ACTIVE", version: nextVersion, updatedAt: now });
      tx.set(
        db.collection("publicListings").doc(listingRef.id),
        buildPublicProjection(listingRef.id, updated, org),
      );

      return {
        resourceId: listingRef.id,
        status: "ACTIVE",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const updateListing = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = UpdateListingSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "updateListing", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const listingRef = db.collection("listings").doc(input.listingId);
      const snap = await tx.get(listingRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = snap.data()!;
      if ((listing.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Listing changed concurrently.");
      }
      if (!["DRAFT", "ACTIVE", "PAUSED"].includes(listing.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Cannot edit listing in current state.");
      }
      const org = await requireActiveMerchantMember(
        tx,
        listing.orgId as string,
        auth.uid,
        listing.type as ListingType,
      );

      const nextOriginal = input.fields.priceOriginalPaisa ?? (listing.priceOriginalPaisa as number);
      const nextSale = input.fields.priceSalePaisa ?? (listing.priceSalePaisa as number);
      if (nextSale >= nextOriginal) {
        fail("invalid-argument", "INVALID_INPUT", "Sale price must be less than original price.");
      }

      const now = Timestamp.now();
      const nextVersion = (listing.version as number) + 1;
      const updates: Record<string, unknown> = {
        version: nextVersion,
        updatedAt: now,
        priceOriginalPaisa: nextOriginal,
        priceSalePaisa: nextSale,
      };
      if (input.fields.title !== undefined) updates.title = input.fields.title;
      if (input.fields.description !== undefined) updates.description = input.fields.description;

      tx.update(listingRef, updates);
      if (listing.status === "ACTIVE") {
        tx.set(
          db.collection("publicListings").doc(listingRef.id),
          buildPublicProjection(listingRef.id, { ...listing, ...updates }, org),
        );
      }

      return {
        resourceId: listingRef.id,
        status: listing.status as string,
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const pauseListing = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ListingStateActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "pauseListing", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const listingRef = db.collection("listings").doc(input.listingId);
      const snap = await tx.get(listingRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = snap.data()!;
      if ((listing.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Listing changed concurrently.");
      }
      if (listing.status !== "ACTIVE") {
        fail("failed-precondition", "INVALID_STATE", "Only ACTIVE listings can be paused.");
      }
      await requireActiveMerchantMember(tx, listing.orgId as string, auth.uid, listing.type as ListingType);

      const nextVersion = (listing.version as number) + 1;
      tx.update(listingRef, { status: "PAUSED", version: nextVersion, updatedAt: Timestamp.now() });
      tx.delete(db.collection("publicListings").doc(listingRef.id));

      return {
        resourceId: listingRef.id,
        status: "PAUSED",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const resumeListing = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ListingStateActionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "resumeListing", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const listingRef = db.collection("listings").doc(input.listingId);
      const snap = await tx.get(listingRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = snap.data()!;
      if ((listing.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Listing changed concurrently.");
      }
      if (listing.status !== "PAUSED") {
        fail("failed-precondition", "INVALID_STATE", "Only PAUSED listings can resume.");
      }
      const org = await requireActiveMerchantMember(
        tx,
        listing.orgId as string,
        auth.uid,
        listing.type as ListingType,
      );
      const now = Timestamp.now();
      if ((listing.effectiveCutoffAt as Timestamp).toMillis() <= now.toMillis()) {
        fail("failed-precondition", "EXPIRED", "Listing cutoff has expired.");
      }
      if ((listing.availableQty as number) <= 0) {
        fail("failed-precondition", "STOCK_UNAVAILABLE", "No available stock to resume.");
      }

      const nextVersion = (listing.version as number) + 1;
      const updated = { ...listing, status: "ACTIVE", version: nextVersion, updatedAt: now };
      tx.update(listingRef, { status: "ACTIVE", version: nextVersion, updatedAt: now });
      tx.set(
        db.collection("publicListings").doc(listingRef.id),
        buildPublicProjection(listingRef.id, updated, org),
      );

      return {
        resourceId: listingRef.id,
        status: "ACTIVE",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const adjustStock = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = AdjustStockSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "adjustStock", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const listingRef = db.collection("listings").doc(input.listingId);
      const snap = await tx.get(listingRef);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Listing not found.");
      const listing = snap.data()!;
      if ((listing.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Listing changed concurrently.");
      }
      if (!["DRAFT", "ACTIVE", "PAUSED"].includes(listing.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Cannot adjust stock in current state.");
      }
      const org = await requireActiveMerchantMember(
        tx,
        listing.orgId as string,
        auth.uid,
        listing.type as ListingType,
      );

      const available = listing.availableQty as number;
      const withdrawn = listing.withdrawnQty as number;
      const total = listing.quantityTotal as number;
      let nextAvailable = available + input.qtyDelta;
      let nextWithdrawn = withdrawn;
      let nextTotal = total;

      if (input.qtyDelta < 0) {
        if (nextAvailable < 0) {
          fail("failed-precondition", "STOCK_UNAVAILABLE", "Cannot withdraw more than uncommitted available stock.");
        }
        nextWithdrawn += Math.abs(input.qtyDelta);
      } else {
        nextTotal += input.qtyDelta;
      }

      // Enforce invariant: total = available + reserved + collected + withdrawn
      const reserved = listing.reservedQty as number;
      const collected = listing.collectedQty as number;
      if (nextTotal !== nextAvailable + reserved + collected + nextWithdrawn) {
        fail("failed-precondition", "INVALID_STATE", "Stock conservation invariant violated.");
      }

      const now = Timestamp.now();
      const nextVersion = (listing.version as number) + 1;
      tx.update(listingRef, {
        availableQty: nextAvailable,
        withdrawnQty: nextWithdrawn,
        quantityTotal: nextTotal,
        version: nextVersion,
        updatedAt: now,
      });

      if (listing.status === "ACTIVE") {
        if (nextAvailable === 0) {
          tx.delete(db.collection("publicListings").doc(listingRef.id));
        } else {
          tx.set(
            db.collection("publicListings").doc(listingRef.id),
            buildPublicProjection(
              listingRef.id,
              { ...listing, availableQty: nextAvailable, version: nextVersion },
              org,
            ),
          );
        }
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "LISTING_STOCK_ADJUSTED",
        entityType: "listing",
        entityId: listingRef.id,
        safeBefore: { availableQty: available, withdrawnQty: withdrawn, quantityTotal: total },
        safeAfter: { availableQty: nextAvailable, withdrawnQty: nextWithdrawn, quantityTotal: nextTotal },
        reason: input.reason,
        requestId: input.requestId,
      });

      return {
        resourceId: listingRef.id,
        status: listing.status as string,
        version: nextVersion,
        serverTime: serverNowIso(),
        availableQty: nextAvailable,
      };
    });
  },
);

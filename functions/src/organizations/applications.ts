import { randomUUID } from "node:crypto";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { getStorage } from "firebase-admin/storage";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { appendAuditLog } from "../shared/audit";
import { isEmulator, requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { normalizePkPhone } from "../shared/phone";
import {
  ALLOWED_MIME_TYPES,
  EVIDENCE_KINDS,
  MAX_EVIDENCE_BYTES,
  MAX_IMAGE_BYTES,
  ORG_TYPES,
  SCHEMA_VERSION,
  serverNowIso,
} from "../shared/types";

const PrepareUploadSchema = z.object({
  requestId: z.string().uuid(),
  kind: z.enum(EVIDENCE_KINDS),
  parentId: z.string().trim().min(1).max(120).optional(),
  mimeType: z.enum(ALLOWED_MIME_TYPES),
  byteSize: z.number().int().positive().max(MAX_EVIDENCE_BYTES),
});

const FinalizeEvidenceSchema = z.object({
  requestId: z.string().uuid(),
  uploadId: z.string().trim().min(4).max(120),
});

const ApplicationFieldsSchema = z.object({
  legalName: z.string().trim().min(2).max(120),
  displayName: z.string().trim().min(2).max(100),
  contactPerson: z.string().trim().min(2).max(80),
  businessPhone: z.string().trim().min(7).max(20),
  cityId: z.string().trim().min(2).max(40),
  areaId: z.string().trim().min(2).max(40),
  address: z.string().trim().min(5).max(250),
  publicConsentAddress: z.boolean().default(false),
  openingHours: z.string().trim().min(2).max(120),
  description: z.string().trim().min(5).max(600),
  registrationNumber: z.string().trim().min(2).max(80).optional(),
  agreedToRules: z.literal(true),
});

const SubmitApplicationSchema = z.object({
  requestId: z.string().uuid(),
  applicationId: z.string().trim().min(4).max(120).optional(),
  requestedOrgType: z.enum(ORG_TYPES),
  submittedFields: ApplicationFieldsSchema,
  evidenceIds: z.array(z.string().trim().min(4).max(120)).min(1).max(10),
});

const WithdrawApplicationSchema = z.object({
  requestId: z.string().uuid(),
  applicationId: z.string().trim().min(4).max(120),
  expectedVersion: z.number().int().positive(),
});

const ReviewApplicationSchema = z.object({
  requestId: z.string().uuid(),
  applicationId: z.string().trim().min(4).max(120),
  decision: z.enum(["START_REVIEW", "REQUEST_CHANGES", "APPROVE", "REJECT"]),
  reason: z.string().trim().min(3).max(500),
  privateNotes: z.string().trim().max(500).optional(),
  expectedVersion: z.number().int().positive(),
});

function extForMime(mime: (typeof ALLOWED_MIME_TYPES)[number]): string {
  switch (mime) {
    case "image/jpeg":
      return "jpg";
    case "image/png":
      return "png";
    case "image/webp":
      return "webp";
    case "application/pdf":
      return "pdf";
  }
}

export const prepareUpload = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = PrepareUploadSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid upload request.");
    }
    const input = parsed.data;
    const isImage = input.mimeType !== "application/pdf";
    if (input.kind === "LISTING_PHOTO" && !isImage) {
      fail("invalid-argument", "INVALID_INPUT", "Listing photos must be JPEG, PNG, or WebP.");
    }
    if (isImage && input.byteSize > MAX_IMAGE_BYTES) {
      fail("invalid-argument", "INVALID_INPUT", "Image exceeds 5 MB maximum.");
    }

    const db = getFirestore();
    return runIdempotent(auth.uid, "prepareUpload", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);

      const uploadId = randomUUID();
      const ext = extForMime(input.mimeType);
      const storagePath = `uploads/${auth.uid}/${uploadId}.${ext}`;
      const now = Timestamp.now();

      tx.set(db.collection("uploadIntents").doc(uploadId), {
        uploadId,
        ownerUid: auth.uid,
        kind: input.kind,
        parentId: input.parentId ?? null,
        mimeType: input.mimeType,
        byteSize: input.byteSize,
        storagePath,
        status: "PENDING",
        createdAt: now,
        expiresAt: Timestamp.fromMillis(now.toMillis() + 60 * 60 * 1000),
      });

      return {
        resourceId: uploadId,
        status: "PENDING",
        version: 1,
        serverTime: serverNowIso(),
        uploadId,
        storagePath,
      };
    });
  },
);

export const finalizeEvidence = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = FinalizeEvidenceSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    // Check upload intent before reading storage metadata
    const intentSnap = await db.collection("uploadIntents").doc(input.uploadId).get();
    if (!intentSnap.exists) {
      fail("not-found", "NOT_FOUND", "Upload intent not found.");
    }
    const intent = intentSnap.data()!;
    if (intent.ownerUid !== auth.uid) {
      fail("permission-denied", "FORBIDDEN", "Upload does not belong to caller.");
    }

    if (intent.status !== "PENDING" || intent.expiresAt.toMillis() <= Date.now()) {
      fail("failed-precondition", "INVALID_STATE", "Upload already finalized or expired.");
    }
    const scanStatus = isEmulator() ? "VERIFIED" : "PENDING";
    const bucket = getStorage().bucket();
    const srcFile = bucket.file(intent.storagePath as string);
    const [exists] = await srcFile.exists();
    if (!exists) {
      fail("failed-precondition", "INVALID_STATE", "Uploaded file not found in storage.");
    }
    const [meta] = await srcFile.getMetadata();
    if (meta.contentType !== intent.mimeType) {
      fail("invalid-argument", "INVALID_INPUT", "Uploaded file type differs from upload intent.");
    }
    const actualSize = Number(meta.size ?? 0);
    if (actualSize <= 0 || actualSize > MAX_EVIDENCE_BYTES) {
      fail("invalid-argument", "INVALID_INPUT", "Uploaded file size is out of bounds.");
    }

    const evidenceId = input.uploadId;
    const destPath = `privateEvidence/${auth.uid}/${evidenceId}/${(intent.storagePath as string).split("/").pop()}`;
    await srcFile.copy(bucket.file(destPath));
    await srcFile.delete({ ignoreNotFound: true });

    return runIdempotent(auth.uid, "finalizeEvidence", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const freshIntent = await tx.get(db.collection("uploadIntents").doc(input.uploadId));
      if (!freshIntent.exists || freshIntent.data()?.status !== "PENDING") {
        fail("failed-precondition", "INVALID_STATE", "Upload already finalized or expired.");
      }

      const now = Timestamp.now();
      const retentionUntil = Timestamp.fromMillis(now.toMillis() + 180 * 24 * 60 * 60 * 1000);
      tx.set(db.collection("evidence").doc(evidenceId), {
        ownerUid: auth.uid,
        orgId: null,
        eventId: null,
        applicationId: intent.parentId ?? null,
        storagePath: destPath,
        kind: intent.kind,
        scanStatus,
        byteSize: actualSize,
        mimeType: intent.mimeType,
        createdAt: now,
        retentionUntil,
        schemaVersion: SCHEMA_VERSION,
      });
      tx.update(db.collection("uploadIntents").doc(input.uploadId), {
        status: "FINALIZED",
        finalizedAt: now,
      });

      return {
        resourceId: evidenceId,
        status: scanStatus,
        version: 1,
        serverTime: serverNowIso(),
        evidenceId,
      };
    });
  },
);

export const submitApplication = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SubmitApplicationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid application data.");
    }
    const input = parsed.data;
    const normalizedBizPhone = normalizePkPhone(input.submittedFields.businessPhone);
    const db = getFirestore();

    return runIdempotent(auth.uid, "submitApplication", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);

      // Validate city/area exists
      const areaSnap = await tx.get(
        db
          .collection("cities")
          .doc(input.submittedFields.cityId)
          .collection("areas")
          .doc(input.submittedFields.areaId),
      );
      if (!areaSnap.exists || areaSnap.data()?.enabled !== true) {
        fail("invalid-argument", "INVALID_INPUT", "Selected city/area is not active.");
      }

      // Validate all evidence docs exist and belong to applicant
      const evSnaps = await Promise.all(
        input.evidenceIds.map((id) => tx.get(db.collection("evidence").doc(id))),
      );
      for (const ev of evSnaps) {
        if (!ev.exists || ev.data()?.ownerUid !== auth.uid) {
          fail("permission-denied", "FORBIDDEN", "Invalid or unauthorized evidence reference.");
        }
        if (ev.get("scanStatus") !== "VERIFIED") {
          fail("failed-precondition", "NOT_VERIFIED", "Evidence must pass scanning before submission.");
        }
      }

      const expectedKind = input.requestedOrgType === "CHARITY" ? "ORG_CHARITY_REG" : "ORG_LICENSE";
      if (!evSnaps.some((ev) => ev.get("kind") === expectedKind)) {
        fail("invalid-argument", "INVALID_INPUT", "Please attach the required registration or licence.");
      }
      const now = Timestamp.now();
      const appRef = input.applicationId
        ? db.collection("applications").doc(input.applicationId)
        : db.collection("applications").doc();

      let nextRevision = 1;
      let nextVersion = 1;

      if (input.applicationId) {
        const existingSnap = await tx.get(appRef);
        if (!existingSnap.exists) {
          fail("not-found", "NOT_FOUND", "Application not found.");
        }
        const existing = existingSnap.data()!;
        if (existing.applicantUid !== auth.uid) {
          fail("permission-denied", "FORBIDDEN", "Not your application.");
        }
        if (existing.status !== "DRAFT" && existing.status !== "NEEDS_CHANGES") {
          fail("failed-precondition", "INVALID_STATE", "Application cannot be edited in its current state.");
        }
        nextRevision = ((existing.revision as number) ?? 1) + 1;
        nextVersion = ((existing.version as number) ?? 1) + 1;
      }

      const fieldsPayload = {
        ...input.submittedFields,
        businessPhone: normalizedBizPhone,
      };

      tx.set(
        appRef,
        {
          applicantUid: auth.uid,
          requestedOrgType: input.requestedOrgType,
          submittedFields: fieldsPayload,
          evidenceIds: input.evidenceIds,
          status: "SUBMITTED",
          submittedAt: now,
          assignedReviewerUid: null,
          userFacingReason: null,
          revision: nextRevision,
          approvedOrgId: null,
          decisionAt: null,
          version: nextVersion,
          updatedAt: now,
          schemaVersion: SCHEMA_VERSION,
        },
        { merge: true },
      );

      for (const evId of input.evidenceIds) {
        tx.update(db.collection("evidence").doc(evId), {
          applicationId: appRef.id,
        });
      }

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "APPLICATION_SUBMITTED",
        entityType: "application",
        entityId: appRef.id,
        safeAfter: {
          requestedOrgType: input.requestedOrgType,
          status: "SUBMITTED",
          revision: nextRevision,
        },
        reason: "Applicant submitted organization application",
        requestId: input.requestId,
      });

      return {
        resourceId: appRef.id,
        status: "SUBMITTED",
        version: nextVersion,
        serverTime: serverNowIso(),
        applicationId: appRef.id,
      };
    });
  },
);

export const withdrawApplication = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = WithdrawApplicationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "withdrawApplication", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const appRef = db.collection("applications").doc(input.applicationId);
      const appSnap = await tx.get(appRef);
      if (!appSnap.exists) {
        fail("not-found", "NOT_FOUND", "Application not found.");
      }
      const app = appSnap.data()!;
      if (app.applicantUid !== auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Not your application.");
      }
      if ((app.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Application was updated; refresh and retry.");
      }
      if (!["SUBMITTED", "UNDER_REVIEW", "NEEDS_CHANGES"].includes(app.status as string)) {
        fail("failed-precondition", "INVALID_STATE", "Cannot withdraw after decision.");
      }

      const nextVersion = (app.version as number) + 1;
      tx.update(appRef, {
        status: "WITHDRAWN",
        version: nextVersion,
        updatedAt: Timestamp.now(),
      });
      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "APPLICATION_WITHDRAWN",
        entityType: "application",
        entityId: appRef.id,
        safeBefore: { status: app.status },
        safeAfter: { status: "WITHDRAWN" },
        reason: "Applicant withdrew application",
        requestId: input.requestId,
      });

      return {
        resourceId: appRef.id,
        status: "WITHDRAWN",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

function defaultCategoriesForOrgType(orgType: (typeof ORG_TYPES)[number]): string[] {
  switch (orgType) {
    case "RESTAURANT":
    case "BAKERY":
      return ["PREPARED"];
    case "GROCERY":
      return ["PACKAGED", "PRODUCE"];
    case "PRODUCE_MERCHANT":
      return ["PRODUCE"];
    case "WEDDING_HALL":
      return ["EVENT_DONATION"];
    case "CHARITY":
      return ["CHARITY_COLLECTION"];
  }
}

export const reviewApplication = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = ReviewApplicationSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid review request.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "reviewApplication", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "REVIEWER");

      const appRef = db.collection("applications").doc(input.applicationId);
      const appSnap = await tx.get(appRef);
      if (!appSnap.exists) {
        fail("not-found", "NOT_FOUND", "Application not found.");
      }
      const app = appSnap.data()!;

      // Non-negotiable §02 / AT-03: no self-approval
      if (app.applicantUid === auth.uid) {
        fail("permission-denied", "FORBIDDEN", "Administrators cannot review or approve their own application.");
      }
      if ((app.version as number) !== input.expectedVersion) {
        fail("aborted", "CONFLICT", "Application changed concurrently; refresh and retry.");
      }

      const currentStatus = app.status as string;
      const now = Timestamp.now();
      const nextVersion = (app.version as number) + 1;

      // Applicants can read their own application. Keep internal comments separate.
      if (input.privateNotes) {
        tx.set(appRef.collection("reviewNotes").doc(input.requestId), {
          authorUid: auth.uid, text: input.privateNotes, createdAt: now,
        });
      }
      if (input.decision === "START_REVIEW") {
        if (currentStatus !== "SUBMITTED") {
          fail("failed-precondition", "INVALID_STATE", "Only submitted applications can enter review.");
        }
        tx.update(appRef, {
          status: "UNDER_REVIEW",
          assignedReviewerUid: auth.uid,
          version: nextVersion,
          updatedAt: now,
        });
        appendAuditLog(tx, {
          actorUid: auth.uid,
          action: "APPLICATION_REVIEW_STARTED",
          entityType: "application",
          entityId: appRef.id,
          safeBefore: { status: currentStatus },
          safeAfter: { status: "UNDER_REVIEW" },
          reason: input.reason,
          requestId: input.requestId,
        });
        return {
          resourceId: appRef.id,
          status: "UNDER_REVIEW",
          version: nextVersion,
          serverTime: serverNowIso(),
        };
      }

      if (currentStatus !== "SUBMITTED" && currentStatus !== "UNDER_REVIEW") {
        fail("failed-precondition", "INVALID_STATE", "Application is not awaiting a review decision.");
      }

      if (input.decision === "REQUEST_CHANGES" || input.decision === "REJECT") {
        const nextStatus = input.decision === "REQUEST_CHANGES" ? "NEEDS_CHANGES" : "REJECTED";
        tx.update(appRef, {
          status: nextStatus,
          assignedReviewerUid: auth.uid,
          userFacingReason: input.reason,
          privateNotes: FieldValue.delete(),
          decisionAt: now,
          version: nextVersion,
          updatedAt: now,
        });
        appendAuditLog(tx, {
          actorUid: auth.uid,
          action: `APPLICATION_${nextStatus}`,
          entityType: "application",
          entityId: appRef.id,
          safeBefore: { status: currentStatus },
          safeAfter: { status: nextStatus },
          reason: input.reason,
          requestId: input.requestId,
        });
        return {
          resourceId: appRef.id,
          status: nextStatus,
          version: nextVersion,
          serverTime: serverNowIso(),
        };
      }

      // APPROVE: atomically create organization, owner membership, public card, and charity profile if needed.
      if (app.approvedOrgId) {
        fail("failed-precondition", "INVALID_STATE", "Application already approved an organization.");
      }
      const fields = app.submittedFields as z.infer<typeof ApplicationFieldsSchema>;
      const orgType = app.requestedOrgType as (typeof ORG_TYPES)[number];
      const orgRef = db.collection("organizations").doc();
      const orgId = orgRef.id;
      const applicantUid = app.applicantUid as string;
      const membershipId = `${orgId}_${applicantUid}`;
      const verifiedCategories = defaultCategoriesForOrgType(orgType);

      tx.set(orgRef, {
        type: orgType,
        ownerUid: applicantUid,
        legalName: fields.legalName,
        displayName: fields.displayName,
        cityId: fields.cityId,
        areaId: fields.areaId,
        status: "ACTIVE",
        verifiedCategories,
        verificationExpiresAt: Timestamp.fromMillis(now.toMillis() + 365 * 24 * 60 * 60 * 1000),
        evidenceVersion: app.revision ?? 1,
        contact: {
          person: fields.contactPerson,
          phone: fields.businessPhone,
        },
        privateAddress: fields.address,
        policyAgreementVersion: "v1",
        openingHours: fields.openingHours,
        description: fields.description,
        registrationNumber: fields.registrationNumber ?? null,
        version: 1,
        createdAt: now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      tx.set(db.collection("memberships").doc(membershipId), {
        orgId,
        uid: applicantUid,
        memberRole: "OWNER",
        permissions: ["MANAGE_ORG", "MANAGE_LISTINGS", "MANAGE_ORDERS", "MANAGE_DONATIONS"],
        active: true,
        joinedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      tx.set(db.collection("publicOrganizations").doc(orgId), {
        orgId,
        displayName: fields.displayName,
        category: orgType,
        cityId: fields.cityId,
        areaId: fields.areaId,
        publicBusinessAddress: fields.publicConsentAddress ? fields.address : null,
        publicPhotoRef: null,
        verificationBadge: "PLATFORM_VERIFIED",
        openingHours: fields.openingHours,
        active: true,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      if (orgType === "CHARITY") {
        tx.set(db.collection("charityProfiles").doc(orgId), {
          enabled: false,
          serviceAreaIds: [fields.areaId],
          foodCapabilities: ["PREPARED", "PACKAGED", "PRODUCE"],
          capacityPerDay: 50,
          operatingHours: fields.openingHours,
          maxPerPickup: 50,
          transportNotes: "",
          updatedAt: now,
          schemaVersion: SCHEMA_VERSION,
        });
      }

      tx.update(appRef, {
        status: "APPROVED",
        assignedReviewerUid: auth.uid,
        userFacingReason: input.reason,
        privateNotes: FieldValue.delete(),
        approvedOrgId: orgId,
        decisionAt: now,
        version: nextVersion,
        updatedAt: now,
      });

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "APPLICATION_APPROVED",
        entityType: "application",
        entityId: appRef.id,
        safeBefore: { status: currentStatus },
        safeAfter: { status: "APPROVED", approvedOrgId: orgId, orgType },
        reason: input.reason,
        requestId: input.requestId,
      });

      return {
        resourceId: appRef.id,
        status: "APPROVED",
        version: nextVersion,
        serverTime: serverNowIso(),
        approvedOrgId: orgId,
      };
    });
  },
);

import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { normalizePkPhone } from "../shared/phone";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { LOCALES, SCHEMA_VERSION, serverNowIso } from "../shared/types";

const locationId = z.string().trim().regex(/^[a-zA-Z0-9_-]{2,40}$/);
const avatarId = z.enum(["panda", "fox", "koala", "tiger"]);

const BootstrapSchema = z.object({
  requestId: z.string().uuid().optional(),
  displayName: z.string().trim().min(2).max(80).optional(),
  cityId: locationId.optional(),
  areaId: locationId.optional(),
  locale: z.enum(LOCALES).optional(),
  consentVersion: z.string().trim().min(1).max(32).optional(),
});

const UpdateProfileSchema = z.object({
  avatarId: avatarId.optional(),
  address: z.string().trim().max(200).optional(),
  requestId: z.string().uuid(),
  displayName: z.string().trim().min(2).max(80).optional(),
  cityId: locationId.optional(),
  areaId: locationId.optional(),
  locale: z.enum(LOCALES).optional(),
  consentVersion: z.string().trim().min(1).max(32).optional(),
});

const RequestDeletionSchema = z.object({
  requestId: z.string().uuid(),
  reason: z.string().trim().min(3).max(300).optional(),
});

export const bootstrapProfile = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = BootstrapSchema.safeParse(request.data ?? {});
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const authUser = await getAuth().getUser(auth.uid);
    if (!authUser.phoneNumber) {
      fail("failed-precondition", "NOT_VERIFIED", "Verified phone number is required.");
    }
    const verifiedPhone = normalizePkPhone(authUser.phoneNumber);

    const db = getFirestore();
    const userRef = db.collection("users").doc(auth.uid);
    const privateRef = db.collection("privateUsers").doc(auth.uid);

    const profileData: FirebaseFirestore.DocumentData = await db.runTransaction(async (tx) => {
      const userSnap = await tx.get(userRef);
      const now = Timestamp.now();

      if (!userSnap.exists) {
        if (input.cityId || input.areaId) {
          if (!input.cityId || !input.areaId ||
              !(await tx.get(db.collection("cities").doc(input.cityId).collection("areas").doc(input.areaId))).get("enabled")) {
            fail("invalid-argument", "INVALID_INPUT", "Choose an enabled city and area.");
          }
        }
        const created = {
          avatarId: "panda",
          profileCompleted: Boolean(input.displayName && input.cityId && input.areaId),
          displayName: input.displayName ?? "KhanaShare User",
          cityId: input.cityId ?? "islamabad",
          areaId: input.areaId ?? "f10",
          locale: input.locale ?? "en",
          status: "ACTIVE",
          consentVersion: input.consentVersion ?? "v1",
          consentAt: now,
          schemaVersion: SCHEMA_VERSION,
          version: 1,
          createdAt: now,
          updatedAt: now,
        };
        tx.set(userRef, created);
        tx.set(privateRef, {
          verifiedPhoneE164: verifiedPhone,
          phoneVerifiedAt: now,
          privateContact: verifiedPhone,
          deletionRequestedAt: null,
          schemaVersion: SCHEMA_VERSION,
          updatedAt: now,
        });
        return created;
      }

      const existing = userSnap.data()!;
      const privateData = (await tx.get(privateRef)).data();
      // Migrate old accounts once. Future routing uses the explicit flag.
      const profileCompleted = existing.profileCompleted ??
        Boolean(existing.displayName && existing.displayName !== "KhanaShare User");
      if (existing.profileCompleted === undefined) tx.update(userRef, { profileCompleted });
      tx.set(
        privateRef,
        {
          verifiedPhoneE164: verifiedPhone,
          ...(privateData?.verifiedPhoneE164 !== verifiedPhone
            ? { privateContact: verifiedPhone, phoneVerifiedAt: now } : {}),
          updatedAt: now,
        },
        { merge: true },
      );
      return { ...existing, profileCompleted, address: privateData?.address ?? "" } as FirebaseFirestore.DocumentData;
    });

    const membershipsSnap = await db
      .collection("memberships")
      .where("uid", "==", auth.uid)
      .where("active", "==", true)
      .get();

    const orgIds = [...new Set(membershipsSnap.docs.map((d) => d.data().orgId as string))];
    const orgMap: Record<string, { displayName: string; type: string; status: string }> = {};
    if (orgIds.length > 0) {
      const orgSnaps = await Promise.all(
        orgIds.map((id) => db.collection("organizations").doc(id).get()),
      );
      for (const snap of orgSnaps) {
        if (snap.exists) {
          const d = snap.data()!;
          orgMap[snap.id] = {
            displayName: d.displayName as string,
            type: d.type as string,
            status: d.status as string,
          };
        }
      }
    }

    const memberships = membershipsSnap.docs
      .map((d) => {
        const data = d.data();
        const org = orgMap[data.orgId as string];
        if (!org || org.status !== "ACTIVE") return null;
        return {
          orgId: data.orgId as string,
          orgName: org.displayName,
          orgType: org.type,
          memberRole: data.memberRole as string,
          permissions: (data.permissions as string[]) ?? [],
        };
      })
      .filter((m): m is NonNullable<typeof m> => m !== null);

    let adminAccess: { active: boolean; capabilities: string[] } | null = null;
    if (auth.token.admin === true) {
      const accessSnap = await db.collection("adminAccess").doc(auth.uid).get();
      if (accessSnap.exists && accessSnap.data()?.active === true) {
        adminAccess = {
          active: true,
          capabilities: (accessSnap.data()?.capabilities as string[]) ?? [],
        };
      }
    }

    return {
      resourceId: auth.uid,
      status: profileData.status as string,
      version: (profileData.version as number) ?? 1,
      serverTime: serverNowIso(),
      profile: {
        uid: auth.uid,
        displayName: profileData.displayName,
        avatarId: profileData.avatarId ?? "panda",
        profileCompleted: profileData.profileCompleted,
        address: profileData.address ?? "",
        cityId: profileData.cityId,
        areaId: profileData.areaId,
        locale: profileData.locale,
        status: profileData.status,
        consentVersion: profileData.consentVersion,
      },
      memberships,
      adminAccess,
    };
  },
);

export const updateProfile = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = UpdateProfileSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "updateProfile", input.requestId, input, async (tx) => {
      const current = await requireActiveUser(tx, auth.uid, { allowIncomplete: true });

      if (Boolean(input.cityId) !== Boolean(input.areaId)) {
        fail("invalid-argument", "INVALID_INPUT", "Select both city and area.");
      }
      if (input.cityId && input.areaId) {
        const areaSnap = await tx.get(
          db.collection("cities").doc(input.cityId).collection("areas").doc(input.areaId),
        );
        if (!areaSnap.exists || areaSnap.data()?.enabled !== true) {
          fail("invalid-argument", "INVALID_INPUT", "Selected city/area is not available.");
        }
      }

      const now = Timestamp.now();
      const nextVersion = ((current.version as number) ?? 1) + 1;
      const updates: Record<string, unknown> = {
        version: nextVersion,
        updatedAt: now,
      };
      if (input.displayName && input.cityId && input.areaId) updates.profileCompleted = true;
      if (input.avatarId !== undefined) updates.avatarId = input.avatarId;
      if (input.address !== undefined) {
        tx.set(db.collection("privateUsers").doc(auth.uid), { address: input.address, updatedAt: now }, { merge: true });
      }
      if (input.displayName !== undefined) updates.displayName = input.displayName;
      if (input.cityId !== undefined) updates.cityId = input.cityId;
      if (input.areaId !== undefined) updates.areaId = input.areaId;
      if (input.locale !== undefined) updates.locale = input.locale;
      if (input.consentVersion !== undefined) {
        updates.consentVersion = input.consentVersion;
        updates.consentAt = now;
      }

      tx.update(db.collection("users").doc(auth.uid), updates);

      return {
        resourceId: auth.uid,
        status: current.status as string,
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

export const requestDeletion = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = RequestDeletionSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    const db = getFirestore();

    return runIdempotent(auth.uid, "requestDeletion", input.requestId, input, async (tx) => {
      const current = await requireActiveUser(tx, auth.uid, { allowIncomplete: true });
      const now = Timestamp.now();
      const nextVersion = ((current.version as number) ?? 1) + 1;

      tx.update(db.collection("users").doc(auth.uid), {
        status: "DELETION_PENDING",
        version: nextVersion,
        updatedAt: now,
      });
      tx.set(
        db.collection("privateUsers").doc(auth.uid),
        { deletionRequestedAt: now, updatedAt: now },
        { merge: true },
      );
      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: "USER_DELETION_REQUESTED",
        entityType: "user",
        entityId: auth.uid,
        safeBefore: { status: current.status },
        safeAfter: { status: "DELETION_PENDING" },
        reason: input.reason ?? "User requested account deletion",
        requestId: input.requestId,
      });

      return {
        resourceId: auth.uid,
        status: "DELETION_PENDING",
        version: nextVersion,
        serverTime: serverNowIso(),
      };
    });
  },
);

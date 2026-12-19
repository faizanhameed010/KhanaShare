import { getAuth } from "firebase-admin/auth";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { appendAuditLog } from "../shared/audit";
import { requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { runIdempotent } from "../shared/idempotency";
import { ADMIN_CAPABILITIES, SCHEMA_VERSION, serverNowIso } from "../shared/types";

const SetAdminAccessSchema = z.object({
  requestId: z.string().uuid(),
  targetUid: z.string().trim().min(4).max(128),
  capabilities: z.array(z.enum(ADMIN_CAPABILITIES)).max(4),
  active: z.boolean(),
  reason: z.string().trim().min(3).max(500),
});

export const setAdminAccess = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = SetAdminAccessSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", parsed.error.issues[0]?.message ?? "Invalid input.");
    }
    const input = parsed.data;
    if (input.targetUid === auth.uid && !input.active) {
      fail("permission-denied", "FORBIDDEN", "Super-admin cannot revoke their own access.");
    }

    const db = getFirestore();
    const result = await runIdempotent(auth.uid, "setAdminAccess", input.requestId, input, async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "SUPER_ADMIN");

      const targetUser = await tx.get(db.collection("users").doc(input.targetUid));
      if (!targetUser.exists) {
        fail("not-found", "NOT_FOUND", "Target user does not exist.");
      }

      const accessRef = db.collection("adminAccess").doc(input.targetUid);
      const existing = await tx.get(accessRef);
      const now = Timestamp.now();

      tx.set(accessRef, {
        active: input.active,
        capabilities: input.active ? input.capabilities : [],
        grantedBy: auth.uid,
        grantedAt: existing.exists ? existing.data()?.grantedAt ?? now : now,
        revokedAt: input.active ? null : now,
        updatedAt: now,
        schemaVersion: SCHEMA_VERSION,
      });

      appendAuditLog(tx, {
        actorUid: auth.uid,
        action: input.active ? "ADMIN_ACCESS_GRANTED" : "ADMIN_ACCESS_REVOKED",
        entityType: "adminAccess",
        entityId: input.targetUid,
        safeBefore: existing.exists
          ? { active: existing.data()?.active, capabilities: existing.data()?.capabilities }
          : null,
        safeAfter: { active: input.active, capabilities: input.active ? input.capabilities : [] },
        reason: input.reason,
        requestId: input.requestId,
      });

      return {
        resourceId: input.targetUid,
        status: input.active ? "ACTIVE" : "REVOKED",
        version: 1,
        serverTime: serverNowIso(),
      };
    });

    // Update Auth custom claims outside Firestore transaction
    const existingAuth = await getAuth().getUser(input.targetUid);
    const prevClaims = existingAuth.customClaims ?? {};
    await getAuth().setCustomUserClaims(input.targetUid, {
      ...prevClaims,
      admin: input.active,
    });

    return result;
  },
);

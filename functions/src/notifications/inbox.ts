import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { requireActiveUser, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { fail } from "../shared/errors";
import { serverNowIso } from "../shared/types";

const MarkReadSchema = z.object({
  notificationId: z.string().trim().min(2).max(120),
});

export const markNotificationRead = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const parsed = MarkReadSchema.safeParse(request.data);
    if (!parsed.success) {
      fail("invalid-argument", "INVALID_INPUT", "Invalid notificationId.");
    }
    const db = getFirestore();
    const ref = db
      .collection("notifications")
      .doc(auth.uid)
      .collection("items")
      .doc(parsed.data.notificationId);

    await db.runTransaction(async (tx) => {
      await requireActiveUser(tx, auth.uid);
      const snap = await tx.get(ref);
      if (!snap.exists) fail("not-found", "NOT_FOUND", "Notification not found.");
      if (snap.data()?.readAt === null) {
        tx.update(ref, { readAt: Timestamp.now() });
      }
    });

    return {
      resourceId: parsed.data.notificationId,
      status: "READ",
      version: 1,
      serverTime: serverNowIso(),
    };
  },
);

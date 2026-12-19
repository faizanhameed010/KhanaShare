import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { onCall } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { requireActiveUser, requireAdmin, requireAuth, shouldEnforceAppCheck } from "../shared/auth";
import { serverNowIso } from "../shared/types";

/**
 * Expires stale ACTIVE listings & uncollected RESERVED/READY orders whose
 * effectiveCutoffAt has passed, preserving stock invariants (§16).
 */
export async function runExpirySweep(now: Timestamp = Timestamp.now()): Promise<{
  expiredListings: number;
  expiredOrders: number;
}> {
  const db = getFirestore();
  let expiredListings = 0;
  let expiredOrders = 0;

  const dueListings = await db
    .collection("listings")
    .where("status", "==", "ACTIVE")
    .where("effectiveCutoffAt", "<=", now)
    .limit(50)
    .get();

  for (const lDoc of dueListings.docs) {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(lDoc.ref);
      if (!snap.exists || snap.data()?.status !== "ACTIVE") return;
      const l = snap.data()!;
      if ((l.effectiveCutoffAt as Timestamp).toMillis() > now.toMillis()) return;
      const avail = l.availableQty as number;
      tx.update(lDoc.ref, {
        status: "EXPIRED",
        availableQty: 0,
        withdrawnQty: (l.withdrawnQty as number) + avail,
        version: (l.version as number) + 1,
        updatedAt: now,
      });
      tx.delete(db.collection("publicListings").doc(lDoc.id));
      expiredListings++;
    });
  }

  const dueOrders = await db
    .collection("orders")
    .where("status", "in", ["RESERVED", "READY"])
    .where("effectiveCutoffAt", "<=", now)
    .limit(50)
    .get();

  for (const oDoc of dueOrders.docs) {
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(oDoc.ref);
      if (!snap.exists || !["RESERVED", "READY"].includes(snap.data()?.status as string)) return;
      const o = snap.data()!;
      if ((o.effectiveCutoffAt as Timestamp).toMillis() > now.toMillis()) return;
      const qty = o.qty as number;

      const lRef = db.collection("listings").doc(o.listingId as string);
      const lSnap = await tx.get(lRef);
      tx.update(oDoc.ref, {
        status: "NO_SHOW",
        statusReason: "Pickup cutoff expired",
        version: (o.version as number) + 1,
        updatedAt: now,
      });
      if (lSnap.exists) {
        const l = lSnap.data()!;
        tx.update(lRef, {
          reservedQty: Math.max(0, (l.reservedQty as number) - qty),
          withdrawnQty: (l.withdrawnQty as number) + qty,
          version: (l.version as number) + 1,
          updatedAt: now,
        });
      }
      expiredOrders++;
    });
  }

  return { expiredListings, expiredOrders };
}

export const scheduledExpirySweep = onSchedule("every 5 minutes", async () => {
  await runExpirySweep();
});

export const runExpirySweepNow = onCall(
  { enforceAppCheck: shouldEnforceAppCheck() },
  async (request) => {
    const auth = requireAuth(request);
    const db = getFirestore();
    await db.runTransaction(async (tx) => {
      await requireActiveUser(tx, auth.uid);
      await requireAdmin(tx, auth, "OPERATIONS");
    });
    const res = await runExpirySweep();
    return {
      resourceId: "expirySweep",
      status: "COMPLETED",
      version: 1,
      serverTime: serverNowIso(),
      ...res,
    };
  },
);

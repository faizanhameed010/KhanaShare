import { createHash } from "node:crypto";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { fail } from "./errors";

export function canonicalDigest(payload: unknown): string {
  const stable = JSON.stringify(sortKeys(payload));
  return createHash("sha256").update(stable).digest("hex");
}

function sortKeys(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(sortKeys);
  if (value !== null && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const key of Object.keys(value as Record<string, unknown>).sort()) {
      out[key] = sortKeys((value as Record<string, unknown>)[key]);
    }
    return out;
  }
  return value;
}

export interface IdempotentResult<T> {
  replayed: boolean;
  data: T;
}

/**
 * Executes `work` inside a Firestore transaction with idempotency receipt
 * stored in `operations/{uid}_{action}_{requestId}`.
 * Replaying the same requestId with the same payload returns the cached result;
 * reusing the same requestId with a different payload throws CONFLICT (§16).
 */
export async function runIdempotent<T extends Record<string, unknown>>(
  uid: string,
  action: string,
  requestId: string,
  payloadForDigest: unknown,
  work: (tx: FirebaseFirestore.Transaction) => Promise<T>,
): Promise<T> {
  const db = getFirestore();
  const opId = `${uid}_${action}_${requestId}`;
  const opRef = db.collection("operations").doc(opId);
  const digest = canonicalDigest(payloadForDigest);

  return db.runTransaction(async (tx) => {
    const existing = await tx.get(opRef);
    if (existing.exists) {
      const data = existing.data()!;
      if (data.requestDigest !== digest) {
        fail(
          "already-exists",
          "CONFLICT",
          "Request ID was reused with different parameters.",
        );
      }
      return data.resultPayload as T;
    }

    const result = await work(tx);
    const now = Timestamp.now();
    const retainUntil = Timestamp.fromMillis(now.toMillis() + 7 * 24 * 60 * 60 * 1000);
    tx.set(opRef, {
      uid,
      action,
      requestId,
      requestDigest: digest,
      resourceId: (result.resourceId as string | undefined) ?? null,
      resultCode: "OK",
      resultPayload: result,
      createdAt: now,
      retainUntil,
    });
    return result;
  });
}

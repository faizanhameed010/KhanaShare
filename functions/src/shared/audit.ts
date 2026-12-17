import { getFirestore, Timestamp } from "firebase-admin/firestore";

export interface AuditEntry {
  actorUid: string;
  action: string;
  entityType: string;
  entityId: string;
  safeBefore?: Record<string, unknown> | null;
  safeAfter?: Record<string, unknown> | null;
  reason: string;
  requestId: string;
}

/**
 * Appends an immutable audit record inside an active Firestore transaction (§11, §14).
 */
export function appendAuditLog(
  tx: FirebaseFirestore.Transaction,
  entry: AuditEntry,
): void {
  const ref = getFirestore().collection("auditLogs").doc();
  tx.set(ref, {
    actorUid: entry.actorUid,
    action: entry.action,
    entityType: entry.entityType,
    entityId: entry.entityId,
    safeBefore: entry.safeBefore ?? null,
    safeAfter: entry.safeAfter ?? null,
    reason: entry.reason,
    requestId: entry.requestId,
    timestamp: Timestamp.now(),
  });
}

#!/usr/bin/env node
/**
 * Out-of-band super-admin bootstrap script (§03).
 * Usage: node scripts/bootstrap-admin.mjs <uid>
 */
import { createRequire } from "node:module";
const require = createRequire(new URL("../functions/package.json", import.meta.url));
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");

const uid = process.argv[2];
if (!uid) {
  console.error("Usage: node scripts/bootstrap-admin.mjs <uid>");
  process.exit(1);
}

const projectId = process.env.FIREBASE_PROJECT_ID || "demo-khanashare";
initializeApp({ projectId });

async function main() {
  const auth = getAuth();
  const db = getFirestore();
  await auth.getUser(uid);
  await auth.setCustomUserClaims(uid, { admin: true });
  const now = Timestamp.now();
  await db.collection("adminAccess").doc(uid).set({
    active: true,
    capabilities: ["REVIEWER", "MODERATOR", "OPERATIONS", "SUPER_ADMIN"],
    grantedBy: "bootstrap-script",
    grantedAt: now,
    revokedAt: null,
    updatedAt: now,
    schemaVersion: 1,
  });
  await db.collection("auditLogs").add({
    actorUid: "bootstrap-script",
    action: "SUPER_ADMIN_BOOTSTRAPPED",
    entityType: "adminAccess",
    entityId: uid,
    safeBefore: null,
    safeAfter: { active: true, capabilities: ["SUPER_ADMIN"] },
    reason: "Out-of-band initial super-admin provisioning",
    requestId: `bootstrap-${Date.now()}`,
    timestamp: now,
  });
  console.log(`Granted SUPER_ADMIN to ${uid} on project ${projectId}.`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});

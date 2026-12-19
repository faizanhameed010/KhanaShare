import { randomUUID } from "node:crypto";
import { initializeApp } from "firebase/app";
import { connectAuthEmulator, getAuth, signInWithCustomToken } from "firebase/auth";
import { connectFirestoreEmulator, doc, getDoc, getFirestore } from "firebase/firestore";
import { connectFunctionsEmulator, getFunctions, httpsCallable } from "firebase/functions";
import { getApps, initializeApp as initializeAdminApp } from "firebase-admin/app";
import { getAuth as getAdminAuth } from "firebase-admin/auth";
import { getFirestore as getAdminFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";

const projectId = "demo-khanashare";

function getAdmin() {
  if (getApps().length === 0) {
    initializeAdminApp({ projectId });
  }
  return { auth: getAdminAuth(), db: getAdminFirestore() };
}

async function createUserClient(uid: string, phone: string, isAdmin = false) {
  const { auth: adminAuth, db: adminDb } = getAdmin();
  try {
    await adminAuth.getUser(uid);
  } catch {
    await adminAuth.createUser({ uid, phoneNumber: phone });
  }
  if (isAdmin) {
    await adminAuth.setCustomUserClaims(uid, { admin: true });
    await adminDb.collection("adminAccess").doc(uid).set({
      active: true,
      capabilities: ["REVIEWER", "SUPER_ADMIN"],
      grantedBy: "test",
      grantedAt: Timestamp.now(),
      schemaVersion: 1,
    });
  }
  const now = Timestamp.now();
  await adminDb.collection("users").doc(uid).set({
    displayName: uid,
    cityId: "islamabad",
    areaId: "f10",
    locale: "en",
    status: "ACTIVE",
    version: 1,
    createdAt: now,
    updatedAt: now,
  });

  const token = await adminAuth.createCustomToken(uid);
  const app = initializeApp({ apiKey: "demo", projectId }, `p4-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);
  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 4 integration — Donations & direct claims (AT-12, AT-13, AT-16)", () => {
  beforeAll(async () => {
    const { db } = getAdmin();
    await db.collection("cities").doc("islamabad").collection("areas").doc("f10").set({
      nameEn: "F-10",
      enabled: true,
    });
  });

  it("AT-12, AT-13, AT-16: individual wedding donation -> admin approve -> confirm actual -> open -> direct + batch claims", async () => {
    const { db } = getAdmin();
    const { functions: hostFn } = await createUserClient("p4-host", "+923007770001");
    const { functions: consumerFn, firestore: consumerFs } = await createUserClient(
      "p4-consumer",
      "+923007770002",
    );
    const { functions: adminFn } = await createUserClient("p4-admin", "+923007770099", true);

    await db.collection("evidence").doc("p4-ev-1").set({
      ownerUid: "p4-host",
      kind: "EVENT_PROOF",
      scanStatus: "VERIFIED",
      createdAt: Timestamp.now(),
    });

    const nowMs = Date.now();
    const created = (
      await httpsCallable(hostFn, "createDonation")({
        requestId: randomUUID(),
        mode: "DIRECT",
        eventFields: {
          eventType: "WEDDING",
          eventAt: new Date(nowMs + 2 * 3600_000).toISOString(),
          cityId: "islamabad",
          areaId: "f10",
          privateVenue: "Private Marquee F-10",
          designatedCollectionPoint: "F-10 Service Gate",
          contactName: "Host",
          crowdPlan: "Token queue at gate",
        },
        donationFields: {
          title: "Wedding Biryani Surplus",
          foodType: "PREPARED",
          description: "Unserved wedding biryani",
          estimatedPortions: 25,
          maxPerClaim: 4,
          pickupStartAt: new Date(nowMs + 3600_000).toISOString(),
          pickupEndAt: new Date(nowMs + 5 * 3600_000).toISOString(),
          safeHandoverAt: new Date(nowMs + 5 * 3600_000).toISOString(),
          storageType: "AMBIENT_HOT",
          storageDeclaration: "Hot insulated containers",
          allergenStatus: "UNKNOWN",
          allergenList: [],
          edibleSafeDeclaration: true,
        },
      })
    ).data as { donationId: string; eventId: string; version: number };

    await httpsCallable(hostFn, "submitDonation")({
      requestId: randomUUID(),
      donationId: created.donationId,
      evidenceIds: ["p4-ev-1"],
      expectedVersion: created.version,
    });

    // AT-12: pending approval is not public and event is inaccessible to consumer
    const pendingPub = await getDoc(doc(consumerFs, "publicDonations", created.donationId));
    expect(pendingPub.exists()).toBe(false);
    await expect(getDoc(doc(consumerFs, "events", created.eventId))).rejects.toThrow();

    // Admin approves schedule
    await httpsCallable(adminFn, "reviewDonation")({
      requestId: randomUUID(),
      donationId: created.donationId,
      decision: "APPROVE_SCHEDULE",
      reason: "Venue & crowd plan verified",
      expectedVersion: 2,
    });

    // AT-16: cannot open before confirming actual food
    await expect(
      httpsCallable(hostFn, "openDonation")({
        requestId: randomUUID(),
        donationId: created.donationId,
        expectedVersion: 3,
      }),
    ).rejects.toThrow(/actual food/i);

    // Host confirms 20 actual portions & opens
    await httpsCallable(hostFn, "confirmActualFood")({
      requestId: randomUUID(),
      donationId: created.donationId,
      actualPortions: 20,
      edibleSafeDeclaration: true,
      packagingIntact: true,
      expectedVersion: 3,
    });
    await httpsCallable(hostFn, "openDonation")({
      requestId: randomUUID(),
      donationId: created.donationId,
      expectedVersion: 4,
    });

    const pubAfterOpen = await getDoc(doc(consumerFs, "publicDonations", created.donationId));
    expect(pubAfterOpen.exists()).toBe(true);
    expect(pubAfterOpen.data()?.availableQty).toBe(20);

    // AT-13: 3 individual + 10 coordinator batch -> 7 left; second individual claim blocked
    await httpsCallable(consumerFn, "reserveDirectClaim")({
      requestId: randomUUID(),
      donationId: created.donationId,
      qty: 3,
      expectedVersion: 5,
    });
    await expect(
      httpsCallable(consumerFn, "reserveDirectClaim")({
        requestId: randomUUID(),
        donationId: created.donationId,
        qty: 1,
        expectedVersion: 6,
      }),
    ).rejects.toThrow(/already have an active claim/i);

    const batchRes = (
      await httpsCallable(hostFn, "reserveCoordinatorBatch")({
        requestId: randomUUID(),
        donationId: created.donationId,
        qty: 10,
        expectedVersion: 6,
      })
    ).data as { claimId: string };

    const donSnap = await db.collection("donations").doc(created.donationId).get();
    expect(donSnap.data()?.availableQty).toBe(7);
    expect(donSnap.data()?.committedQty).toBe(13);

    // Record batch handover -> handedOverQty becomes 10
    await donSnap.ref.update({ effectiveCutoffAt: Timestamp.now() });
    await expect(httpsCallable(hostFn, "recordBatchHandover")({
      requestId: randomUUID(),
      claimId: batchRes.claimId,
      actualHandedOverQty: 10,
      expectedVersion: 1,
    })).rejects.toThrow(/cutoff/i);
    await donSnap.ref.update({ effectiveCutoffAt: donSnap.get("effectiveCutoffAt") });
    await httpsCallable(hostFn, "recordBatchHandover")({
      requestId: randomUUID(),
      claimId: batchRes.claimId,
      actualHandedOverQty: 10,
      expectedVersion: 1,
    });
    const afterHandover = await db.collection("donations").doc(created.donationId).get();
    expect(afterHandover.data()?.handedOverQty).toBe(10);
    expect(afterHandover.data()?.committedQty).toBe(3);
  }, 30_000);
});

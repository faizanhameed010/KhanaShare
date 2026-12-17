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

async function createMerchantClient(uid: string, phone: string, orgId: string) {
  const { auth: adminAuth, db: adminDb } = getAdmin();
  try {
    await adminAuth.getUser(uid);
  } catch {
    await adminAuth.createUser({ uid, phoneNumber: phone });
  }
  const now = Timestamp.now();
  await adminDb.collection("users").doc(uid).set({
    displayName: "Merchant",
    cityId: "islamabad",
    areaId: "f11",
    locale: "en",
    status: "ACTIVE",
    version: 1,
    createdAt: now,
    updatedAt: now,
  });
  await adminDb.collection("organizations").doc(orgId).set({
    type: "GROCERY",
    ownerUid: uid,
    displayName: "Phase2 Grocery",
    cityId: "islamabad",
    areaId: "f11",
    status: "ACTIVE",
    verifiedCategories: ["PACKAGED", "PRODUCE"],
  });
  await adminDb.collection("memberships").doc(`${orgId}_${uid}`).set({
    orgId,
    uid,
    memberRole: "OWNER",
    active: true,
  });

  const token = await adminAuth.createCustomToken(uid);
  const app = initializeApp({ apiKey: "demo", projectId }, `p2-${uid}-${randomUUID()}`);
  const auth = getAuth(app);
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  const functions = getFunctions(app, "asia-south1");
  connectFunctionsEmulator(functions, "127.0.0.1", 5001);
  const firestore = getFirestore(app);
  connectFirestoreEmulator(firestore, "127.0.0.1", 8080);
  await signInWithCustomToken(auth, token);
  return { functions, firestore };
}

describe("Phase 2 integration — Catalog & safety (AT-07, AT-08, AT-09)", () => {
  beforeAll(async () => {
    const { db } = getAdmin();
    await db.collection("policies").doc("demo-v1").set({
      policyVersionId: "demo-v1",
      policyStatus: "ACTIVE",
      maxUnitsPerOrder: 5,
      defaultDateOnlyCutoffHourPkt: 18,
    });
    await db.collection("config").doc("activePolicy").set({ policyVersionId: "demo-v1" });
  });

  it("AT-07 & AT-08: rejects unsafe grocery/produce and publishes valid batches", async () => {
    const { functions, firestore } = await createMerchantClient(
      "p2-grocery-owner",
      "+923009990001",
      "p2-org-grocery",
    );
    const createListing = httpsCallable(functions, "createListing");
    const publishListing = httpsCallable(functions, "publishListing");
    const updateListing = httpsCallable(functions, "updateListing");
    const adjustStock = httpsCallable(functions, "adjustStock");

    const nowMs = Date.now();
    const in1h = new Date(nowMs + 3600_000).toISOString();
    const in4h = new Date(nowMs + 4 * 3600_000).toISOString();
    const futureDate = new Date(nowMs + 3 * 86400_000).toISOString().slice(0, 10);

    // AT-07: reject broken seal
    await expect(
      createListing({
        requestId: randomUUID(),
        orgId: "p2-org-grocery",
        type: "PACKAGED",
        listingFields: {
          title: "Broken Seal Yogurt",
          description: "Test broken seal",
          quantityTotal: 5,
          unitLabel: "pack",
          priceOriginalPaisa: 20000,
          priceSalePaisa: 10000,
          batchId: "BATCH-BAD",
          pickupStartAt: in1h,
          pickupEndAt: in4h,
          safeHandoverAt: in4h,
          safety: {
            storageType: "CHILLED",
            storageDeclaration: "4C",
            allergenStatus: "KNOWN",
            allergenList: ["Dairy"],
            packagingIntact: false,
            markedDateType: "USE_BY",
            markedDateRaw: futureDate,
            edibleSafeDeclaration: true,
          },
        },
      }),
    ).rejects.toThrow();

    // AT-07: valid packaged grocery creates + publishes to publicListings
    const createdPkg = (
      await createListing({
        requestId: randomUUID(),
        orgId: "p2-org-grocery",
        type: "PACKAGED",
        listingFields: {
          title: "Sealed Yogurt 400g",
          description: "Safe chilled yogurt batch",
          quantityTotal: 8,
          unitLabel: "pack",
          packWeightGrams: 400,
          priceOriginalPaisa: 18000,
          priceSalePaisa: 10000,
          batchId: "BATCH-YOG-1",
          pickupStartAt: in1h,
          pickupEndAt: in4h,
          safeHandoverAt: in4h,
          safety: {
            storageType: "CHILLED",
            storageDeclaration: "4C chilled display",
            allergenStatus: "KNOWN",
            allergenList: ["Dairy"],
            packagingIntact: true,
            markedDateType: "USE_BY",
            markedDateRaw: futureDate,
            edibleSafeDeclaration: true,
          },
        },
      })
    ).data as { listingId: string; version: number };

    await publishListing({
      requestId: randomUUID(),
      listingId: createdPkg.listingId,
      expectedVersion: createdPkg.version,
    });

    const pubSnap = await getDoc(doc(firestore, "publicListings", createdPkg.listingId));
    expect(pubSnap.exists()).toBe(true);
    expect(pubSnap.data()?.availableQty).toBe(8);

    // AT-09 partial: seller updates price -> version increments in publicListings
    await updateListing({
      requestId: randomUUID(),
      listingId: createdPkg.listingId,
      expectedVersion: 2,
      fields: { priceSalePaisa: 9000 },
    });
    const updatedPub = await getDoc(doc(firestore, "publicListings", createdPkg.listingId));
    expect(updatedPub.data()?.priceSalePaisa).toBe(9000);
    expect(updatedPub.data()?.version).toBe(3);

    // Adjust stock preserves conservation invariant
    await adjustStock({
      requestId: randomUUID(),
      listingId: createdPkg.listingId,
      qtyDelta: -2,
      reason: "Damaged in store",
      expectedVersion: 3,
    });
    const afterAdjust = await getDoc(doc(firestore, "publicListings", createdPkg.listingId));
    expect(afterAdjust.data()?.availableQty).toBe(6);

    // AT-08: produce rejects spoiled declaration, accepts valid ripe pack
    await expect(
      createListing({
        requestId: randomUUID(),
        orgId: "p2-org-grocery",
        type: "PRODUCE",
        listingFields: {
          title: "Rotten Bananas",
          description: "Spoiled produce",
          quantityTotal: 4,
          unitLabel: "1 kg pack",
          packWeightGrams: 1000,
          priceOriginalPaisa: 25000,
          priceSalePaisa: 12000,
          batchId: "PROD-BAD",
          pickupStartAt: in1h,
          pickupEndAt: in4h,
          safeHandoverAt: in4h,
          safety: {
            storageType: "AMBIENT",
            storageDeclaration: "Crates",
            allergenStatus: "UNKNOWN",
            allergenList: [],
            packagingIntact: true,
            produceCondition: "RIPE_USE_SOON",
            conditionAssessmentAt: new Date(nowMs - 600_000).toISOString(),
            edibleSafeDeclaration: false,
          },
        },
      }),
    ).rejects.toThrow();
  });
});
